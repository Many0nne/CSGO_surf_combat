-- Choix en texte à ombre décalée d'avant la refonte (#130), encore utilisé par la récompense du jour (DailyRewardBlock,
-- remplacée par les missions, #731) : un clic à la souris système déclenche l'action.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local Motion = UITheme.Motion

export type Choice = {
	button: GuiButton,
	setSelected: (boolean) -> (),
	setEnabled: (boolean) -> (),
	reset: () -> (),
}

local MenuShot = {}

local DISABLED_TRANSPARENCY = 0.6

type ChoiceProps = {
	action: () -> (),
}

-- Cette méthode permet de brancher survol et clic sur un bouton du menu lorsqu'un choix est créé ;
-- `paint(hovering, selected, enabled)` redessine le bouton à chaque changement d'état.
local function bindChoice(button: GuiButton, props: ChoiceProps, paint: (boolean, boolean, boolean) -> ()): Choice
	local hovering, selected, enabled = false, false, true

	local function refresh()
		paint(hovering, selected, enabled)
	end

	button.MouseEnter:Connect(function()
		hovering = true
		refresh()
	end)
	button.MouseLeave:Connect(function()
		hovering = false
		refresh()
	end)
	button.Activated:Connect(function()
		if not enabled then
			return
		end
		props.action()
	end)

	return {
		button = button,
		setSelected = function(value: boolean)
			selected = value
			refresh()
		end,
		setEnabled = function(value: boolean)
			enabled = value
			refresh()
		end,
		reset = function()
			hovering = false
			refresh()
		end,
	}
end

-- Cette méthode permet de créer un choix en texte à ombre décalée lorsqu'un écran est construit : rouge d'impact au
-- survol, `selectedColor` pour l'élément actif. Le bouton prend la taille de son texte.
function MenuShot.textChoice(props: {
	text: string,
	font: Font,
	size: number,
	color: Color3,
	selectedColor: Color3?,
	parent: Instance,
	position: UDim2?,
	anchor: Vector2?,
	layoutOrder: number?,
	action: () -> (),
}): Choice
	local button = UIKit.create("TextButton", {
		Name = props.text,
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.new(),
		AnchorPoint = props.anchor or Vector2.zero,
		Position = props.position or UDim2.new(),
		LayoutOrder = props.layoutOrder or 0,
		Parent = props.parent,
	})
	local label, shadow = UIKit.shadowedText(button, {
		Name = "Label",
		Text = props.text,
		FontFace = props.font,
		TextSize = props.size,
		TextColor3 = props.color,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.new(),
		ZIndex = 2,
	}, if props.size >= 26 then 3 else 2)
	shadow.ZIndex = 1
	local shadowRest = shadow.TextTransparency
	return bindChoice(
		button,
		{ action = props.action },
		function(hovering: boolean, selected: boolean, enabled: boolean)
			local color = if enabled and hovering
				then C.HitRed
				elseif selected then props.selectedColor or props.color
				else props.color
			UIKit.tween(label, Motion.Hover, {
				TextColor3 = color,
				TextTransparency = enabled and 0 or DISABLED_TRANSPARENCY,
			})
			UIKit.tween(shadow, Motion.Hover, { TextTransparency = enabled and shadowRest or 0.9 })
		end
	)
end

return MenuShot
