-- Menu en partie (#157, touche PlayerSettings.MENU_KEY) : REPRENDRE, RÉGLAGES (l'écran SettingsMenu, ouvert par-dessus en
-- présentation « modal ») et MENU PRINCIPAL. La partie ne se met pas en pause (FFA multijoueur) : le menu est une
-- surcouche sur un voile sombre qui retient les clics ; tant qu'il est ouvert, la souris est libre, les touches de jeu
-- sont coupées (InputModule), le crosshair et l'affichage des touches sont masqués. Il route aussi la touche du menu et
-- Échap pour tout le client : saisie de touche des Réglages d'abord, menu en partie, puis Réglages du menu principal.
-- Rendu de la refonte (#772 étape 5, sources/Jeu-Menu.dc.html) : bloc de menu, « La partie continue » puis une colonne de
-- boutons de 320 x 56 à x = 480, y = 236 (REPRENDRE en bouton principal ambre, les autres secondaires, 12 px d'écart),
-- voile Veil à 0,22 ; chrono visible au-dessus (RoundHUD). Vues et règles : InGameMenuRules (testées).
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local PlayerSettings = require(ReplicatedStorage.Shared.PlayerSettings)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local GamepadCursor = require(script.Parent.Parent.input.GamepadCursor)
local InputModule = require(script.Parent.Parent.input.InputModule)
local KeyBindings = require(ReplicatedStorage.Shared.KeyBindings)
local HUDState = require(script.Parent.HUDState)
local InGameMenuRules = require(script.Parent.InGameMenuRules)
local SettingsMenu = require(script.Parent.SettingsMenu)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local Motion = UITheme.Motion

type View = InGameMenuRules.View

local InGameMenu = {}

local MENU_KEY = Enum.KeyCode[PlayerSettings.MENU_KEY]
-- Manette (#276) : bouton du menu (croix haut, Start est pris par Roblox) et retour (B, comme Échap)
local PAD_MENU = (Enum.KeyCode :: any)[KeyBindings.GAMEPAD_BUTTONS.menu]
local PAD_BACK = (Enum.KeyCode :: any)[KeyBindings.GAMEPAD_BUTTONS.back]
-- Colonne (cotes de sources/Jeu-Menu.dc.html) : légende de 26 px et 8 px de marge, boutons de 320 x 56, 12 px d'écart
local COLUMN = Vector2.new(480, 236)
local COLUMN_WIDTH = 320
local BUTTON_HEIGHT = 56
local BUTTON_GAP = 12
local BUTTON_PAD = 20 -- marge d'un libellé plus long que le bouton (QUITTER L'ENTRAÎNEMENT) : le bouton s'élargit
local LEGEND_HEIGHT = 26
local LEGEND_MARGIN = 8
local BACKDROP_TRANSPARENCY = 0.22 -- Veil à 0,22 (mesuré sur Jeu-Menu.png : 78 % d'opacité)
local SETTINGS_BACKDROP_TRANSPARENCY = 0.18 -- Veil à 0,82 sous les Réglages (sources/Reglages.dc.html, en partie)
local BACKDROP_ORDER = 2 -- sous la page (3, comme SettingsMenu), au-dessus du HUD (0)
local PAGE_ORDER = 3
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

local deps: Deps?
-- Écran du menu (bloc de menu) et sa colonne de boutons, qui entre en fondu avec 12 px de montée
local pageGui: ScreenGui?
local column: Frame
local backdropGui: ScreenGui
local backdrop: Frame
local view: View = "closed"
local refreshToggle: () -> () = function() end -- relit le libellé du choix de plus (Deps.toggle)
-- Action qui quitte la partie, masquée pendant le tutoriel (#702)
local leaveButton: UIKit.Control? = nil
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

-- Cette méthode permet de poser ou retirer tout ce qui couvre la partie (voile, souris, touches de jeu ; via HUDState,
-- crosshair et affichage des touches masqués) lorsque le menu s'ouvre ou se ferme.
local function applyOverlay(isOpen: boolean)
	InputModule.setSuspended(isOpen)
	HUDState.setMenuOpen(isOpen)
	GamepadCursor.request("inGameMenu", isOpen)
	backdropGui.Enabled = isOpen
	if isOpen then
		holdMouse()
		backdrop.BackgroundTransparency = 1
		UIKit.tween(backdrop, Motion.Enter, { BackgroundTransparency = BACKDROP_TRANSPARENCY })
	else
		releaseMouse()
	end
end

-- Cette méthode permet de passer à une vue (fermé, accueil du menu, Réglages) lorsque le joueur agit ou que l'état du
-- jeu change ; la vue est posée avant de fermer les Réglages, dont le rappel de fermeture la relit.
local function setView(newView: View)
	local built = pageGui
	if not built or newView == view then
		return
	end
	local previous = view
	view = newView
	local isOpen = InGameMenuRules.isOpen(newView)
	if isOpen ~= InGameMenuRules.isOpen(previous) then
		applyOverlay(isOpen)
	end
	if newView == "main" then
		refreshToggle()
		built.Enabled = true
		-- Entrée de page de la charte : fondu et 12 px de montée (Motion.Enter)
		UIKit.reveal(column, 0, 12)
	else
		-- Fermé d'un coup : les Réglages ou la partie prennent la place tout de suite
		built.Enabled = false
	end
	-- Voile Veil : 0,22 sous l'accueil du menu (Jeu-Menu.png), 0,82 sous les Réglages (Jeu-Reglages.png)
	local settingsVeil = newView == "settings"
	if isOpen then
		UIKit.tween(backdrop, Motion.Enter, {
			BackgroundTransparency = if settingsVeil then SETTINGS_BACKDROP_TRANSPARENCY else BACKDROP_TRANSPARENCY,
		})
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

-- Cette méthode permet de poser un bouton de la colonne (320 x 56, élargi si son libellé ne tient pas) lorsque le menu
-- est construit : `primary` pour REPRENDRE (seul bouton ambre), secondaire sinon.
local function columnButton(label: string, order: number, primary: boolean, action: () -> ()): UIKit.Control
	local props = {
		Name = "Button" .. order,
		Size = UDim2.fromOffset(COLUMN_WIDTH, BUTTON_HEIGHT),
		AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = order,
	}
	local button = if primary
		then UIKit.primaryButton(column, label, props)
		else UIKit.secondaryButton(column, label, props)
	UIKit.padding(button.Instance, 0, BUTTON_PAD, 0, BUTTON_PAD)
	Locale.apply(button.Instance, label)
	button.onActivated(action)
	return button
end

-- Cette méthode permet de construire la colonne du menu (légende, REPRENDRE, RÉGLAGES, bouton de la démo en
-- entraînement, MENU PRINCIPAL) lorsque l'écran est construit.
local function buildChoices(parent: Frame, leaveLabel: string, toggle: { label: () -> string, action: () -> () }?)
	column = UIKit.frame({
		Name = "Choices",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(COLUMN.X, COLUMN.Y),
		Size = UDim2.fromOffset(COLUMN_WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Parent = parent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, BUTTON_GAP),
		Parent = column,
	})
	-- La partie n'est pas en pause : le joueur reste exposé tant que le menu est ouvert
	local legend = UIKit.frame({
		Name = "Legend",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(COLUMN_WIDTH, LEGEND_HEIGHT + LEGEND_MARGIN),
		LayoutOrder = 0,
		Parent = column,
	})
	local legendText = UIKit.text({
		Name = "Text",
		Text = "La partie continue",
		FontFace = F.BodySemi,
		TextSize = UITheme.TextSize.Label,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, LEGEND_HEIGHT),
		Parent = legend,
	})
	Locale.apply(legendText, "La partie continue")
	columnButton("REPRENDRE", 1, true, function()
		choose("resume")
	end)
	columnButton("RÉGLAGES", 2, false, function()
		choose("settings")
	end)
	-- Entraînement (#345, décision de l'utilisateur du 17/12) : MASQUER / AFFICHER LA DÉMO en 4e bouton secondaire
	if toggle then
		local toggleButton = columnButton(toggle.label(), 3, false, function()
			toggle.action()
			refreshToggle()
		end)
		-- Cette méthode permet de réécrire le libellé du bouton de la démo lorsque le menu s'ouvre ou qu'il vient d'être
		-- cliqué.
		refreshToggle = function()
			Locale.apply(toggleButton.Instance, toggle.label())
		end
	end
	leaveButton = columnButton(leaveLabel, 4, false, function()
		choose("leave")
	end)
end

-- Cette méthode permet de construire le menu et de brancher la touche du menu et Échap lorsque le client démarre.
function InGameMenu.init(newDeps: Deps)
	if pageGui then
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
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = BACKDROP_TRANSPARENCY,
		Parent = backdropGui,
	})
	local built = UIKit.create("ScreenGui", {
		Name = "InGameMenu",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = PAGE_ORDER,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	pageGui = built
	buildChoices(UIKit.menuBlock(built).block, newDeps.leaveLabel or "MENU PRINCIPAL", newDeps.toggle)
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
	if leaveButton then
		leaveButton.Instance.Visible = visible
	end
end

-- Cette méthode permet de savoir si le menu en partie couvre le jeu lorsqu'un module doit ignorer ses entrées (barre
-- d'armes).
function InGameMenu.isOpen(): boolean
	return InGameMenuRules.isOpen(view)
end

return InGameMenu
