-- Volets « DÉPLOIEMENT » entre le menu et le jeu : se ferment sur LANCER, se rouvrent quand le personnage apparaît (ou
-- après un délai de sécurité). Fond os, libellé Ground et curseur qui va et vient sur un trait, comme l'écran de
-- chargement (#772, étape 3 : docs/ui/refonte/ecrans/Deploiement.png ; cotes partagées dans LoadingRules.LAYOUT). Sous
-- l'écran de chargement (#480, arrivée sur l'entraînement), ils se ferment d'un coup : l'écran, identique, leur passe
-- le relais sans rien montrer.
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local UIKit = require(script.Parent.UIKit)
local LoadingRules = require(ReplicatedFirst:WaitForChild("LoadingRules"))
local LoadingScreen = require(ReplicatedFirst:WaitForChild("LoadingScreen"))

local C = UITheme.Colors
local Motion = UITheme.Motion
local L = LoadingRules.LAYOUT
-- Aller-retour du curseur sur le trait, sans fin (comme l'écran de chargement)
local SWEEP = TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)

-- Délai maximal volets fermés si le spawn n'arrive pas (évite un écran bloqué)
local SAFETY_OPEN_DELAY = 6

local Transition = {}

local gui: ScreenGui
local topPanel: Frame
local bottomPanel: Frame
local label: TextLabel
local labelScale: UIScale
local blockScale: UIScale
local track: Frame
local cursor: Frame
local sweep: Tween? = nil
local closed = false
local generation = 0

-- Cette méthode permet de créer un volet (moitié d'écran, os) lorsque la transition est construite.
local function makePanel(root: Frame, isTop: boolean): Frame
	return UIKit.frame({
		Name = isTop and "TopPanel" or "BottomPanel",
		Size = UDim2.fromScale(1, 0.5),
		BackgroundColor3 = C.Bone,
		Parent = root,
	})
end

-- Cette méthode permet de faire aller et venir le curseur sur le trait lorsque les volets sont fermés, ou de l'arrêter.
local function setSweep(on: boolean)
	if sweep then
		sweep:Cancel()
		sweep = nil
	end
	if not on then
		return
	end
	cursor.Position = UDim2.fromOffset(0, 0)
	sweep = UIKit.tween(cursor, SWEEP, { Position = UDim2.fromOffset(L.TrackWidth - L.CursorWidth, 0) })
end

-- Cette méthode permet de rendre le trait et son curseur visibles ou transparents (instantané, ou en `info`) lorsque le
-- libellé apparaît ou disparaît.
local function setTrack(visible: boolean, info: TweenInfo?)
	local goals = {
		track = { BackgroundTransparency = if visible then L.TrackTransparency else 1 },
		cursor = { BackgroundTransparency = if visible then 0 else 1 },
	}
	if info then
		UIKit.tween(track, info, goals.track)
		UIKit.tween(cursor, info, goals.cursor)
	else
		track.BackgroundTransparency = goals.track.BackgroundTransparency
		cursor.BackgroundTransparency = goals.cursor.BackgroundTransparency
	end
end

-- Cette méthode permet de mettre le bloc du libellé à l'échelle de la fenêtre (LoadingRules.scale) lorsque la transition
-- est construite ou que la fenêtre change.
local function fitScale()
	local camera = workspace.CurrentCamera
	if camera then
		blockScale.Scale = LoadingRules.scale(camera.ViewportSize.X, camera.ViewportSize.Y)
	end
end

-- Cette méthode permet de placer les volets hors écran lorsque la transition est ouverte ou réinitialisée.
local function restOpen()
	topPanel.Position = UDim2.fromScale(0, -0.5)
	bottomPanel.Position = UDim2.fromScale(0, 1)
end

function Transition.init()
	gui = UIKit.create("ScreenGui", {
		Name = "Transition",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 50,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local root = UIKit.frame({ Name = "Root", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = gui })
	topPanel = makePanel(root, true)
	bottomPanel = makePanel(root, false)
	-- Bloc de la maquette (1280 x 720) centré et mis à l'échelle : libellé et trait y gardent leurs cotes
	local block = UIKit.frame({
		Name = "Block",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(L.Width, L.Height),
		ZIndex = 2,
		Parent = root,
	})
	blockScale = UIKit.create("UIScale", { Parent = block })
	label = UIKit.text({
		Name = "Label",
		Text = "DÉPLOIEMENT",
		FontFace = UITheme.Fonts.Display,
		TextSize = L.LabelSize,
		TextColor3 = C.Ground,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, L.LabelTop),
		Size = UDim2.fromOffset(L.Width, L.LabelHeight),
		TextTransparency = 1,
		ZIndex = 2,
		Parent = block,
	})
	labelScale = UIKit.create("UIScale", { Parent = label })
	track = UIKit.frame({
		Name = "Track",
		Position = UDim2.fromOffset((L.Width - L.TrackWidth) / 2, L.TrackTop),
		Size = UDim2.fromOffset(L.TrackWidth, L.TrackHeight),
		BackgroundColor3 = C.Ground,
		BackgroundTransparency = 1,
		ZIndex = 2,
		Parent = block,
	})
	cursor = UIKit.frame({
		Name = "Cursor",
		Size = UDim2.fromOffset(L.CursorWidth, L.TrackHeight),
		BackgroundColor3 = C.Ground,
		BackgroundTransparency = 1,
		ZIndex = 3,
		Parent = track,
	})
	fitScale()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(fitScale)
	end
	restOpen()
end

-- Cette méthode permet de fermer les volets puis d'appeler `onClosed` lorsque le joueur tire sur JOUER.
function Transition.close(onClosed: (() -> ())?)
	if not gui then
		if onClosed then
			onClosed()
		end
		return
	end
	generation += 1
	local myGeneration = generation
	closed = true
	gui.Enabled = true
	restOpen()
	label.TextTransparency = 1
	labelScale.Scale = 1.6
	setTrack(false)

	if LoadingScreen.isCovering() then
		-- Caché par l'écran de chargement : fermé d'un coup, prêt quand il se retire (LoadingScreen.uncover instantané)
		topPanel.Position = UDim2.fromScale(0, 0)
		bottomPanel.Position = UDim2.fromScale(0, 0.5)
		label.TextTransparency = 0
		labelScale.Scale = 1
		setTrack(true)
		setSweep(true)
		if onClosed then
			onClosed()
		end
	else
		UIKit.tween(topPanel, Motion.Shutter, { Position = UDim2.fromScale(0, 0) })
		local tween = UIKit.tween(bottomPanel, Motion.Shutter, { Position = UDim2.fromScale(0, 0.5) })
		tween.Completed:Connect(function()
			if myGeneration ~= generation then
				return
			end
			UIKit.tween(label, Motion.Pop, { TextTransparency = 0 })
			UIKit.tween(labelScale, Motion.Pop, { Scale = 1 })
			setTrack(true, Motion.Pop)
			setSweep(true)
			if onClosed then
				onClosed()
			end
		end)
	end

	task.delay(SAFETY_OPEN_DELAY, function()
		if myGeneration == generation and closed then
			Transition.open()
		end
	end)
end

-- Cette méthode permet de rouvrir les volets sur le jeu lorsque le personnage local est prêt.
function Transition.open()
	if not gui or not closed then
		return
	end
	closed = false
	generation += 1
	local myGeneration = generation
	UIKit.tween(label, Motion.Exit, { TextTransparency = 1 })
	setTrack(false, Motion.Exit)
	UIKit.tween(topPanel, Motion.Shutter, { Position = UDim2.fromScale(0, -0.5) })
	local tween = UIKit.tween(bottomPanel, Motion.Shutter, { Position = UDim2.fromScale(0, 1) })
	tween.Completed:Connect(function()
		if myGeneration == generation then
			setSweep(false)
			gui.Enabled = false
		end
	end)
end

-- Cette méthode permet de savoir si les volets couvrent l'écran lorsque l'orchestrateur décide de les rouvrir.
function Transition.isClosed(): boolean
	return closed
end

return Transition
