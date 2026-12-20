-- Confirmation d'un kill du joueur local sous le viseur, charte « Podium » (maquette G-HUD, docs/ui.md « HUD en partie
-- (charte Podium) ») : pastille jaune inclinée « +1 · NOM » (HUDRules.killConfirmText), 48 px sous le centre de
-- l'écran, tenue SHOW_TIME s puis effacée. Une seule pastille, construite au démarrage et réécrite à chaque kill : rien
-- n'est créé pendant la partie (#606).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local EffectClock = require(script.Parent.Parent.systems.game.EffectClock)
local HUDRules = require(script.Parent.HUDRules)
local UIKit = require(script.Parent.UIKit)

local PC = UITheme.Podium.Colors
local Motion = UITheme.Motion

-- Cotes de la maquette (px à 1080p, G-HUD.html) : pastille de 39 px, haut à 588 (48 px sous le centre), 21 px de marge
local DROP = 48
local HEIGHT = 39
local PAD = 21
local CSS = 22
local SHOW_TIME = 1.5

local KillConfirm = {}

local gui: ScreenGui?
local pill: Frame
local fill: Frame
local label: TextLabel
local token = 0

-- Cette méthode permet de construire la pastille (masquée) lorsque le client démarre.
function KillConfirm.init()
	if gui then
		return
	end
	local screenGui = UIKit.create("ScreenGui", {
		Name = "KillConfirm",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.None, -- centre exact de l'écran, celui du viseur
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	gui = screenGui
	local root = UIKit.scaledRoot(screenGui, false, true)
	pill, fill = UIKit.slant({
		Name = "Pill",
		Color = PC.Signal,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.5, DROP),
		Size = UDim2.fromOffset(200, HEIGHT),
		Parent = root,
	})
	label = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = CSS,
		kind = "display",
		TextColor3 = PC.Ink,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, HEIGHT),
		ZIndex = 2,
		Parent = pill,
	})
	-- Cette méthode permet de caler la pastille sur son texte lorsqu'il change.
	local function fit()
		local units = pill.AbsoluteSize.Y / HEIGHT
		if units > 0 then
			pill.Size = UDim2.fromOffset(label.AbsoluteSize.X / units + 2 * PAD, HEIGHT)
		end
	end
	label:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
end

-- Cette méthode permet de montrer « +1 · NOM » sous le viseur lorsque le joueur local tue quelqu'un, puis de l'effacer ;
-- un kill suivant remplace le nom et relance la tenue.
function KillConfirm.show(victim: string, victimIsBot: boolean?)
	if not gui then
		return
	end
	token += 1
	local current = token
	label.Text = HUDRules.killConfirmText(victim, victimIsBot)
	fill.BackgroundTransparency = 0
	label.TextTransparency = 0
	gui.Enabled = true
	EffectClock.delay(SHOW_TIME, function()
		if current ~= token then
			return
		end
		UIKit.tween(fill, Motion.Exit, { BackgroundTransparency = 1 })
		UIKit.tween(label, Motion.Exit, { TextTransparency = 1 })
		EffectClock.delay(Motion.Exit.Time, function()
			if current == token and gui then
				gui.Enabled = false
			end
		end)
	end)
end

-- Cette méthode permet de retirer la pastille tout de suite lorsque le joueur quitte la partie ou meurt.
function KillConfirm.hide()
	token += 1
	if gui then
		gui.Enabled = false
	end
end

return KillConfirm
