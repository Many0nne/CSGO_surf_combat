-- Lignes des Réglages en charte « Podium », communes aux deux habillages (SettingsPodium, page du menu principal,
-- maquette H-Reglages ; SettingsModal, surcouche du menu en partie, maquette M-Reglages-Partie) : nom en Roboto
-- Condensed 700 24 et filet blanc à 8 % ; curseur à rail incliné de 20° et valeur Oswald 30 éditable ; choix fermé
-- « ‹ VALEUR › » à boutons fantômes ; touche en keycap + CHANGER ; case d'aperçu du viseur. Seules la hauteur des lignes
-- et la largeur réservée au nom changent d'un habillage à l'autre.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local PodiumPage = require(script.Parent.PodiumPage)
local SettingsRules = require(script.Parent.SettingsRules)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local SettingsRows = {}

-- Cotes des maquettes (px à 1080p, H-Reglages.html et M-Reglages-Partie.html : mêmes contrôles)
local ROW_RULE = 1.5
local ROW_RULE_TRANSPARENCY = 0.92
local LABEL_CSS = 24
local GAP = 24
-- Curseur : rail de 315 x 9 incliné de 20°, poignée de 15 x 30 cernée d'encre (3 px), valeur Oswald 30 sur 96 px
local VALUE_WIDTH = 96
local VALUE_CSS = 30
local RAIL_WIDTH = 315
local RAIL_HEIGHT = 9
local RAIL_ANGLE = 20
local RAIL_TRANSPARENCY = 0.82
local RAIL_RIGHT = VALUE_WIDTH + GAP + RAIL_WIDTH -- bord gauche du rail, depuis le bord droit de la ligne
local HANDLE = Vector2.new(15, 30)
local HANDLE_RING = 3
local HIT_MARGIN = 15
-- Choix « ‹ VALEUR › » : boutons fantômes de 45, valeur Oswald 26 sur 255 px, 9 px d'écart
local ARROW = 45
local ARROW_CSS = 21
local ARROW_STROKE = 1.5
local ARROW_STROKE_TRANSPARENCY = 0.7
local CHOICE_WIDTH = 255
local CHOICE_CSS = 26
local CHOICE_GAP = 9
-- Touche : keycap de 45 de haut (66 au moins, 18 de marge), ombre de 4 px dessous ; « CHANGER » sur 90 px
local KEY_HEIGHT = 45
local KEY_MIN = 66
local KEY_PAD = 18
local KEY_CSS = 21
local CHANGE_WIDTH = 90
local CHANGE_CSS = 18
local REFUSAL_CSS = 18
-- Cases de l'aperçu du viseur : libellé en haut à gauche (15 px sur la maquette, plancher du texte)
local PREVIEW_LABEL_CSS = 16
SettingsRows.PreviewPanes = {
	{ name = "CLAIR", background = Color3.fromRGB(230, 225, 214), text = Color3.fromRGB(106, 111, 120) },
	{ name = "SOMBRE", background = Color3.fromRGB(42, 46, 55), text = Color3.fromRGB(138, 144, 155) },
}
-- Largeur d'un choix « ‹ VALEUR › » complet (flèches comprises)
SettingsRows.ChoiceWidth = 2 * (ARROW + CHOICE_GAP) + CHOICE_WIDTH

export type Options = {
	rowHeight: number, -- 72 sur la page du menu principal, 69 en partie
	labelWidth: number, -- largeur réservée au nom, à gauche
}

export type Rows = {
	rowY: (category: SettingsRules.CategoryFrame, index: number) -> number,
	row: (category: SettingsRules.CategoryFrame, index: number, name: string) -> (Frame, TextLabel),
	slider: (row: Frame, label: TextLabel) -> SettingsRules.SliderParts,
	picker: (
		row: Frame,
		options: { SettingsRules.PickerOption },
		width: number?,
		keycap: boolean,
		onStep: (step: number) -> ()
	) -> (index: number) -> (),
	key: (row: Frame, text: string, onClick: () -> ()) -> SettingsRules.KeyParts,
	previewPane: (parent: GuiObject, index: number, position: UDim2, size: Vector2) -> Frame,
}

-- Cette méthode permet de construire les lignes Podium d'un habillage des Réglages lorsqu'il s'initialise : `surface`
-- (page ou surcouche Podium) éteint les survols à sa fermeture, `options` donne la hauteur des lignes et la place du nom.
function SettingsRows.new(surface: PodiumPage.Surface, options: Options): Rows
	local rowHeight = options.rowHeight
	local labelWidth = options.labelWidth
	local rows = {}

	-- Cette méthode permet de donner le haut d'une ligne de rang `index` (0 en tête) lorsqu'elle est posée ou déplacée.
	function rows.rowY(category: SettingsRules.CategoryFrame, index: number): number
		return category.top + index * rowHeight
	end

	-- Cette méthode permet de créer une ligne vide (nom en Roboto Condensed 700 24, filet blanc à 8 % en bas) lorsqu'un
	-- réglage est ajouté.
	function rows.row(category: SettingsRules.CategoryFrame, index: number, name: string): (Frame, TextLabel)
		local row = UIKit.frame({
			Name = name,
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, rows.rowY(category, index)),
			Size = UDim2.fromOffset(category.width, rowHeight),
			Parent = category.frame,
		})
		UIKit.frame({
			Name = "Rule",
			BackgroundColor3 = PC.Text,
			BackgroundTransparency = ROW_RULE_TRANSPARENCY,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, ROW_RULE),
			Parent = row,
		})
		local label = UIKit.podiumText({
			Name = "Name",
			Text = name,
			css = LABEL_CSS,
			FontFace = PF.BodyBold,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.new(0, labelWidth, 1, 0),
			Parent = row,
		})
		return row, label
	end

	-- Cette méthode permet de dessiner un curseur (rail blanc à 18 % incliné de 20°, partie remplie en jaune, poignée
	-- blanche cernée d'encre, valeur Oswald 30 éditable) lorsqu'un réglage à curseur est ajouté.
	function rows.slider(row: Frame, _label: TextLabel): SettingsRules.SliderParts
		local track = UIKit.frame({
			Name = "Rail",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(1, -RAIL_RIGHT, 0.5, 0),
			Size = UDim2.fromOffset(RAIL_WIDTH, RAIL_HEIGHT),
			Parent = row,
		})
		UIKit.slant({
			Name = "Back",
			Color = PC.Text,
			Transparency = RAIL_TRANSPARENCY,
			Angle = RAIL_ANGLE,
			Size = UDim2.fromScale(1, 0) + UDim2.fromOffset(0, RAIL_HEIGHT),
			Parent = track,
		})
		local fill = UIKit.slant({
			Name = "Fill",
			Color = PC.Signal,
			Angle = RAIL_ANGLE,
			Size = UDim2.fromOffset(0, RAIL_HEIGHT),
			ZIndex = 2,
			Parent = track,
		})
		local handle = UIKit.frame({
			Name = "Handle",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0, 0.5),
			Size = UDim2.fromOffset(HANDLE.X + 2 * HANDLE_RING, HANDLE.Y + 2 * HANDLE_RING),
			ZIndex = 3,
			Parent = track,
		})
		UIKit.slant({
			Name = "Ring",
			Color = PC.Ink,
			Angle = RAIL_ANGLE,
			Size = UDim2.fromOffset(HANDLE.X + 2 * HANDLE_RING, HANDLE.Y + 2 * HANDLE_RING),
			Parent = handle,
		})
		UIKit.slant({
			Name = "Grip",
			Color = PC.Text,
			Angle = RAIL_ANGLE,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(HANDLE.X, HANDLE.Y),
			ZIndex = 2,
			Parent = handle,
		})
		local hit = UIKit.create("TextButton", {
			Name = "Track",
			Text = "",
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(1, -(RAIL_RIGHT + HIT_MARGIN), 0.5, 0),
			Size = UDim2.fromOffset(RAIL_WIDTH + 2 * HIT_MARGIN, rowHeight - 12),
			ZIndex = 4,
			Parent = row,
		})
		local valueBox = UIKit.podiumText({
			className = "TextBox",
			Name = "Value",
			Text = "",
			css = VALUE_CSS,
			kind = "display",
			TextXAlignment = Enum.TextXAlignment.Right,
			ClearTextOnFocus = false,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			Size = UDim2.fromOffset(VALUE_WIDTH, 44),
			ZIndex = 2,
			Parent = row,
		}) :: any
		-- Saisie au clavier : filet jaune sous la valeur tant qu'elle est éditée (état actif)
		local underline = UIKit.frame({
			Name = "Underline",
			BackgroundColor3 = PC.Signal,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 3),
			Visible = false,
			Parent = valueBox,
		})
		valueBox.Focused:Connect(function()
			underline.Visible = true
		end)
		valueBox.FocusLost:Connect(function()
			underline.Visible = false
		end)
		return {
			hit = hit,
			track = track,
			valueBox = valueBox,
			paint = function(fraction: number)
				fill.Visible = fraction > 0
				fill.Size = UDim2.fromOffset(RAIL_WIDTH * fraction, RAIL_HEIGHT)
				handle.Position = UDim2.fromScale(fraction, 0.5)
			end,
		}
	end

	-- Cette méthode permet de poser une touche (keycap claire à texte d'encre, ombre dessous, jaune en saisie) suivie de
	-- « CHANGER » dans une rangée alignée à droite lorsqu'une ligne de touche est construite ; un clic sur l'une ou
	-- l'autre appelle `onClick`. Renvoie le texte de la touche, son fond et le libellé de refus (à gauche).
	local function keyGroup(row: Frame, onClick: () -> ()): (TextButton, TextButton, TextLabel)
		local group = UIKit.frame({
			Name = "Key",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			Size = UDim2.new(1, -labelWidth, 0, KEY_HEIGHT),
			Parent = row,
		})
		UIKit.create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, GAP),
			Parent = group,
		})
		local refusal = UIKit.podiumText({
			Name = "Refusal",
			Text = "",
			css = REFUSAL_CSS,
			FontFace = PF.BodyBold,
			TextColor3 = PC.Danger,
			TextXAlignment = Enum.TextXAlignment.Right,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, KEY_HEIGHT),
			LayoutOrder = 1,
			Parent = group,
		})
		local _, capLabel = PodiumPage.keycap(group, {
			css = KEY_CSS,
			height = KEY_HEIGHT,
			pad = KEY_PAD,
			min = KEY_MIN,
			className = "TextButton",
			layoutOrder = 2,
		})
		local cap = capLabel :: any
		local change = UIKit.podiumText({
			className = "TextButton",
			Name = "Change",
			Text = "CHANGER",
			css = CHANGE_CSS,
			FontFace = PF.BodyBold,
			TextColor3 = PC.Text2,
			TextXAlignment = Enum.TextXAlignment.Right,
			Size = UDim2.fromOffset(CHANGE_WIDTH, KEY_HEIGHT),
			LayoutOrder = 3,
			Parent = group,
		}) :: any
		for _, button in { cap, change } do
			button.Activated:Connect(onClick)
			button.MouseEnter:Connect(function()
				change.TextColor3 = PC.Text
			end)
			button.MouseLeave:Connect(function()
				change.TextColor3 = PC.Text2
			end)
		end
		surface.onHide(function()
			change.TextColor3 = PC.Text2
		end)
		return cap, change, refusal
	end

	-- Cette méthode permet de dessiner un choix fermé lorsqu'un réglage à choix est ajouté : « ‹ VALEUR › » (boutons
	-- fantômes inclinés, valeur Oswald 26 en blanc, en gris si elle est coupée, dans sa teinte pour une couleur), ou une
	-- keycap + CHANGER qui passe à l'option suivante (`keycap`, gestes de molette de TOUCHES). Renvoie de quoi afficher
	-- l'option `index`.
	function rows.picker(
		row: Frame,
		choices: { SettingsRules.PickerOption },
		_width: number?,
		keycap: boolean,
		onStep: (number) -> ()
	): (number) -> ()
		if keycap then
			local cap = keyGroup(row, function()
				onStep(1)
			end)
			return function(index: number)
				Locale.apply(cap, choices[index].label)
			end
		end
		local group = UIKit.frame({
			Name = "Picker",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			Size = UDim2.fromOffset(SettingsRows.ChoiceWidth, ARROW),
			Parent = row,
		})
		for _, arrow in
			{
				{ text = "‹", step = -1, x = 0 },
				{ text = "›", step = 1, x = ARROW + CHOICE_GAP * 2 + CHOICE_WIDTH },
			}
		do
			local box, hit, reset = PodiumPage.ghost({
				Name = if arrow.step < 0 then "Previous" else "Next",
				Position = UDim2.fromOffset(arrow.x, 0),
				Size = UDim2.fromOffset(ARROW, ARROW),
				Parent = group,
			}, ARROW_STROKE, ARROW_STROKE_TRANSPARENCY)
			UIKit.podiumText({
				Name = "Glyph",
				Text = arrow.text,
				css = ARROW_CSS,
				FontFace = PF.BodyBold,
				TextXAlignment = Enum.TextXAlignment.Center,
				Size = UDim2.fromScale(1, 1),
				ZIndex = 2,
				Parent = box,
			})
			hit.Activated:Connect(function()
				onStep(arrow.step)
			end)
			surface.onHide(reset)
		end
		local value = UIKit.podiumText({
			Name = "Value",
			Text = "",
			css = CHOICE_CSS,
			kind = "display",
			TextXAlignment = Enum.TextXAlignment.Center,
			Position = UDim2.fromOffset(ARROW + CHOICE_GAP, 0),
			Size = UDim2.fromOffset(CHOICE_WIDTH, ARROW),
			Parent = group,
		})
		return function(index: number)
			local option = choices[index]
			Locale.apply(value, option.label)
			value.TextColor3 = option.color or (if SettingsRules.isOffValue(option.value) then PC.Text2 else PC.Text)
		end
	end

	-- Cette méthode permet de dessiner une touche réglable (keycap + CHANGER, jaune pendant la saisie, refus en rouge à
	-- sa gauche) lorsqu'une ligne de touche est ajoutée.
	function rows.key(row: Frame, text: string, onClick: () -> ()): SettingsRules.KeyParts
		local cap, _change, refusal = keyGroup(row, onClick)
		Locale.apply(cap, text)
		return {
			setText = function(value: string)
				Locale.apply(cap, value)
			end,
			setSelected = function(selected: boolean)
				cap.BackgroundColor3 = if selected then PC.Signal else PC.Keycap
			end,
			setHint = function(value: string)
				if value == "" then
					refusal.Text = ""
				else
					Locale.apply(refusal, value)
				end
			end,
		}
	end

	-- Cette méthode permet de poser une case d'aperçu du viseur (CLAIR pour `index` 1, SOMBRE pour 2 : fond, libellé en
	-- haut à gauche) lorsqu'un habillage construit l'aperçu ; renvoie le point central où le viseur se dessine.
	function rows.previewPane(parent: GuiObject, index: number, position: UDim2, size: Vector2): Frame
		local entry = SettingsRows.PreviewPanes[index]
		local pane = UIKit.frame({
			Name = entry.name,
			BackgroundColor3 = entry.background,
			Position = position,
			Size = UDim2.fromOffset(size.X, size.Y),
			ClipsDescendants = true,
			Parent = parent,
		})
		UIKit.podiumText({
			Name = "Label",
			Text = entry.name,
			css = PREVIEW_LABEL_CSS,
			FontFace = PF.BodyBold,
			TextColor3 = entry.text,
			Position = UDim2.fromOffset(9, 6),
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 20),
			ZIndex = 2,
			Parent = pane,
		})
		return UIKit.frame({
			Name = "Center",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(0, 0),
			Parent = pane,
		})
	end

	return rows :: any
end

return SettingsRows
