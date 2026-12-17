-- Commandes tactiles, minimum jouable (#276) : joystick de déplacement qui naît sous le pouce à gauche, glisser à droite
-- pour viser (FPSCamera.addTouchLook), boutons d'action à droite (tir, saut, accroupi, lunette, recharge, arme suivante)
-- et en haut (menu, classement). Les boutons passent par les mêmes actions que le clavier et la manette (InputModule).
-- Affiché seulement en partie (HUD de jeu, menu fermé) et si le tactile est le dernier appareil utilisé (InputDevice).
-- Les contrôles tactiles de Roblox sont coupés (StarterPlayer.DevTouchMovementMode = Scriptable, default.project.json).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local UITheme = require(ReplicatedStorage.Shared.UITheme)
local Locale = require(ReplicatedStorage.Shared.Locale)
local FPSCamera = require(script.Parent.Parent.camera.FPSCamera)
local InputDevice = require(script.Parent.Parent.input.InputDevice)
local InputModule = require(script.Parent.Parent.input.InputModule)
local HUDRules = require(script.Parent.HUDRules)
local HUDState = require(script.Parent.HUDState)
local InGameMenu = require(script.Parent.InGameMenu)
local RoundHUD = require(script.Parent.RoundHUD)
local UIKit = require(script.Parent.UIKit)
local WeaponBar = require(script.Parent.WeaponBar)

local C = UITheme.Colors
local F = UITheme.Fonts

local TouchControls = {}

-- Refonte #772 étape 6 (sources/Jeu-Tactile.dc.html) : disques en aplat Veil sans contour, texte Titillium gras os en
-- casse de phrase ; appuyé, le bouton passe en os plein, texte Ground (décision de l'utilisateur du 17/12 : tous
-- sombres au repos, Tir compris). Places et diamètres inchangés. Stick flottant inchangé (STICK_RADIUS, sous le pouce) :
-- seul son style change, aplat Veil et manette os (décision du 17/12, pas l'anneau fixe de 160 px de la maquette).
local STICK_RADIUS = 60 -- px (repère 720 px de haut) : course du pouce pour un stick à fond
local KNOB_SIZE = 50
local BUTTON_TRANSPARENCY = 0.45
local RING_TRANSPARENCY = 0.55 -- maquette : rgba(12, 14, 18, .45)
-- Tailles de texte (px CSS de la maquette, convertis par UITheme.css comme les écrans refaits) : Tir 22, Saut 18, les
-- autres 16 (plancher de la charte)
local TEXT_FIRE = UITheme.css(22)
local TEXT_JUMP = UITheme.css(18)
local TEXT_SMALL = UITheme.css(16)

local gui: ScreenGui?
local root: Frame?
-- Remises au repos des boutons, appelées quand les commandes se masquent
local releases: { () -> () } = {}

-- Cette méthode permet de convertir une position d'écran (px réels) dans le repère de la racine mise à l'échelle
-- lorsque le joystick suit un doigt.
local function toRoot(position: Vector3): Vector2
	local frame = root :: Frame
	local scale = frame.AbsoluteSize.Y / 720
	return (Vector2.new(position.X, position.Y) - frame.AbsolutePosition) / scale
end

-- Cette méthode permet d'actionner l'arme en main (tir) lorsque le bouton TIR est touché ; WeaponSystem décide si elle
-- peut tirer (Tool.Activated, comme le clic gauche et R2), puis répète le tir tant que le bouton est tenu (#473).
local function fire()
	InputModule.setTouchPointer("fire", true)
	local character = Players.LocalPlayer.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	if tool then
		tool:Activate()
	end
end

-- Cette méthode permet de créer un bouton rond qui appelle `onDown` / `onUp` au toucher et au relâchement lorsque les
-- commandes sont construites ; `name` nomme l'Instance, `text` est le libellé français (traduit par Locale),
-- `position` place son centre, `size` son diamètre et `textSize` son texte (px).
local function button(
	name: string,
	text: string,
	position: UDim2,
	size: number,
	textSize: number,
	onDown: () -> (),
	onUp: (() -> ())?
)
	local frame = UIKit.frame({
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = position,
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = BUTTON_TRANSPARENCY,
		Active = true,
		ZIndex = 3,
		Parent = root,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = frame })
	local label = UIKit.create("TextLabel", {
		Name = "Label",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		TextColor3 = C.Bone,
		FontFace = F.BodyBold,
		TextSize = textSize,
		ZIndex = 4,
		Parent = frame,
	}) :: TextLabel
	Locale.apply(label, text)
	-- Cette méthode permet de peindre le bouton au repos (Veil, texte os) ou appuyé (os plein, texte Ground).
	local function paint(pressed: boolean)
		frame.BackgroundColor3 = if pressed then C.Bone else C.Veil
		frame.BackgroundTransparency = if pressed then 0 else BUTTON_TRANSPARENCY
		label.TextColor3 = if pressed then C.Ground else C.Bone
	end
	local touches: { [InputObject]: true } = {}
	frame.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		if next(touches) == nil then
			paint(true)
			onDown()
		end
		touches[input] = true
	end)
	frame.InputEnded:Connect(function(input)
		if not touches[input] then
			return
		end
		touches[input] = nil
		if next(touches) == nil then
			paint(false)
			if onUp then
				onUp()
			end
		end
	end)
	-- Commandes masquées doigt posé : le relâchement n'arrivera plus, le bouton repart au repos
	table.insert(releases, function()
		table.clear(touches)
		paint(false)
	end)
end

-- Cette méthode permet de construire le joystick de gauche lorsque les commandes sont construites : il apparaît sous le
-- pouce, la distance au point de départ (bornée à STICK_RADIUS) donne la position du stick (InputModule.setTouchMove).
local function buildStick()
	local zone = UIKit.frame({
		Name = "MoveZone",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(0.4, 1),
		Active = true,
		ZIndex = 1,
		Parent = root,
	})
	local ring = UIKit.frame({
		Name = "Ring",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(STICK_RADIUS * 2, STICK_RADIUS * 2),
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = RING_TRANSPARENCY,
		Visible = false,
		ZIndex = 2,
		Parent = root,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = ring })
	local knob = UIKit.frame({
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(KNOB_SIZE, KNOB_SIZE),
		BackgroundColor3 = C.Bone,
		ZIndex = 3,
		Parent = ring,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = knob })

	local finger: InputObject?
	local origin = Vector2.zero
	zone.InputBegan:Connect(function(input)
		if finger or input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		finger = input
		origin = toRoot(input.Position)
		ring.Position = UDim2.fromOffset(origin.X, origin.Y)
		knob.Position = UDim2.fromScale(0.5, 0.5)
		ring.Visible = true
	end)
	UserInputService.InputChanged:Connect(function(input)
		if input ~= finger then
			return
		end
		local offset = toRoot(input.Position) - origin
		if offset.Magnitude > STICK_RADIUS then
			offset = offset.Unit * STICK_RADIUS
		end
		knob.Position = UDim2.new(0.5, offset.X, 0.5, offset.Y)
		-- Écran : y vers le bas ; stick : y en avant
		InputModule.setTouchMove(Vector2.new(offset.X, -offset.Y) / STICK_RADIUS)
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input ~= finger then
			return
		end
		finger = nil
		ring.Visible = false
		InputModule.setTouchMove(Vector2.zero)
	end)
end

-- Cette méthode permet de construire la zone de visée (droite de l'écran, sous les boutons) lorsque les commandes sont
-- construites : chaque glisser de doigt fait tourner la caméra (px réels, comme la souris).
local function buildLook()
	local zone = UIKit.frame({
		Name = "LookZone",
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0.4, 0),
		Size = UDim2.fromScale(0.6, 1),
		Active = true,
		ZIndex = 1,
		Parent = root,
	})
	local fingers: { [InputObject]: Vector3 } = {}
	zone.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			fingers[input] = input.Position
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		local last = fingers[input]
		if last then
			local delta = input.Position - last
			fingers[input] = input.Position
			FPSCamera.addTouchLook(Vector2.new(delta.X, delta.Y))
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		fingers[input] = nil
	end)
end

-- Cette méthode permet d'afficher les commandes seulement en partie au tactile lorsque l'état du HUD ou l'appareil
-- changent ; masquées, plus rien n'est tenu (joystick au repos, boutons relâchés).
local function update()
	if not gui then
		return
	end
	local hud = HUDState.get()
	local show = InputDevice.get() == "touch" and HUDRules.gameHudVisible(hud.gameState) and not hud.menuOpen
	if gui.Enabled and not show then
		InputModule.setTouchMove(Vector2.zero)
		for _, action in { "jump", "crouch" } do
			InputModule.setTouchAction(action :: any, false)
		end
		InputModule.setTouchPointer("fire", false)
		InputModule.setTouchPointer("aim", false)
		RoundHUD.setTouchScoreboard(false)
		for _, release in releases do
			release()
		end
	end
	gui.Enabled = show
end

-- Cette méthode permet de construire les commandes tactiles lorsque le client démarre sur un appareil tactile ; rien
-- n'est créé sans écran tactile.
function TouchControls.init()
	if gui or not UserInputService.TouchEnabled then
		return
	end
	local screenGui = UIKit.create("ScreenGui", {
		Name = "TouchControls",
		Enabled = false,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 1, -- au-dessus du HUD (0), sous le menu en partie (2)
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	gui = screenGui
	root = UIKit.scaledRoot(screenGui)
	buildStick()
	buildLook()
	-- Grappe d'actions à droite, à mi-hauteur (la barre d'armes occupe le bas à droite)
	button("Fire", "Tir", UDim2.new(1, -110, 0.5, 40), 100, TEXT_FIRE, fire, function()
		InputModule.setTouchPointer("fire", false)
	end)
	button("Jump", "Saut", UDim2.new(1, -230, 0.5, 110), 76, TEXT_JUMP, function()
		InputModule.setTouchAction("jump", true)
	end, function()
		InputModule.setTouchAction("jump", false)
	end)
	button("Crouch", "Accr.", UDim2.new(1, -240, 0.5, 0), 60, TEXT_SMALL, function()
		InputModule.setTouchAction("crouch", true)
	end, function()
		InputModule.setTouchAction("crouch", false)
	end)
	button("Aim", "Visée", UDim2.new(1, -120, 0.5, -70), 60, TEXT_SMALL, function()
		InputModule.setTouchPointer("aim", true)
	end, function()
		InputModule.setTouchPointer("aim", false)
	end)
	button("Weapon", "Arme", UDim2.new(1, -40, 0.5, -170), 54, TEXT_SMALL, WeaponBar.cycleNext)
	-- En haut à droite : menu en partie et classement tenu
	button("Menu", "Menu", UDim2.new(1, -50, 0, 50), 56, TEXT_SMALL, InGameMenu.pressMenuKey)
	button("Scores", "Scores", UDim2.new(1, -120, 0, 50), 56, TEXT_SMALL, function()
		RoundHUD.setTouchScoreboard(true)
	end, function()
		RoundHUD.setTouchScoreboard(false)
	end)
	HUDState.onChanged(update)
	InputDevice.onChanged(update)
	update()
end

return TouchControls
