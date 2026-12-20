-- Habillage des Réglages du menu principal, charte « Podium » (maquette H-Reglages, docs/ui.md « Réglages (charte
-- Podium) ») : fond d'encre opaque ; colonne à gauche (RÉGLAGES · Enregistré aussitôt, une ligne par catégorie avec son
-- compte d'options, la catégorie ouverte en jaune, RÉTABLIR en bas) ; grand bloc violet rayé « RÉGLAGES » à droite,
-- panneau d'encre à coin coupé posé dessus : titre de la catégorie, aide, lignes de 72 px (curseur à rail incliné,
-- choix « ‹ VALEUR › », touche en keycap + CHANGER). La logique (valeurs, enregistrement, saisie des touches) est dans
-- SettingsMenu ; ce module ne fait que dessiner (SettingsRules.Skin).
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

local SettingsPodium = {}

-- Cotes de la maquette (px à 1080p, H-Reglages.html). Colonne : relatives à son haut (x 48, y 126)
local CAT_HEIGHT = 75
local CAT_PITCH = 84 -- 75 + 9
local CAT_NAME_CSS = 28
local RESET_HEIGHT = 69
local RESET_PAD = 42
local RESET_CSS = 26
-- Panneau posé sur le bloc : ancré au bord droit (60 px, comme x 942 + 918 = 1860), du haut (144) au bas (36)
local PANEL_RIGHT = 60
local PANEL_TOP = 144
local PANEL_BOTTOM = 36
local PANEL_WIDTH = 918
local PANEL_CUT = 42
local PAD_X = 42
local PAD_Y = 36
local HEAD_HEIGHT = 62 -- titre Oswald 42, interligne normal
local HEAD_CSS = 42
local HINT_CSS = 18
local ROWS_TOP = PAD_Y + HEAD_HEIGHT + 18
local CONTENT_WIDTH = PANEL_WIDTH - 2 * PAD_X -- 834
local ROW_HEIGHT = 72
local ROW_RULE = 1.5
local ROW_RULE_TRANSPARENCY = 0.92
local LABEL_CSS = 24
local LABEL_WIDTH = 375
local GAP = 24
-- Curseur : rail de 315 x 9 incliné de 20°, poignée de 15 x 30 cernée d'encre (3 px), valeur Oswald 30 sur 96 px
local VALUE_WIDTH = 96
local VALUE_CSS = 30
local RAIL_WIDTH = 315
local RAIL_HEIGHT = 9
local RAIL_ANGLE = 20
local RAIL_TRANSPARENCY = 0.82
local RAIL_X = CONTENT_WIDTH - VALUE_WIDTH - GAP - RAIL_WIDTH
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
-- Aperçu du viseur, au-dessus des lignes de VISEUR : deux cases de 225 x 99, 15 px d'écart, libellé en haut à gauche
local PREVIEW = Vector2.new(225, 99)
local PREVIEW_GAP = 15
local PREVIEW_LABEL_CSS = 16 -- 15 sur la maquette, plancher du texte
local PREVIEW_PANES = {
	{ name = "CLAIR", background = Color3.fromRGB(230, 225, 214), text = Color3.fromRGB(106, 111, 120) },
	{ name = "SOMBRE", background = Color3.fromRGB(42, 46, 55), text = Color3.fromRGB(138, 144, 155) },
}
local SLAB_WORD = "RÉGLAGES"

-- Cette méthode permet de construire l'habillage Podium des Réglages (son ScreenGui sous la barre du menu,
-- DisplayOrder 2 comme le lobby) lorsque SettingsMenu s'initialise.
function SettingsPodium.new(): SettingsRules.Skin
	local page = PodiumPage.new("SettingsPage", P.Slab.Settings, SLAB_WORD, "RÉGLAGES", "Enregistré aussitôt")
	local root = page.root
	local column = page.column

	-- Panneau opaque posé sur le bloc, coin haut droit coupé
	local panel = PodiumPage.panel(page, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -PANEL_RIGHT, 0, PANEL_TOP),
		Size = UDim2.new(0, PANEL_WIDTH, 1, -(PANEL_TOP + PANEL_BOTTOM)),
	}, PANEL_CUT)
	local heading = UIKit.podiumText({
		Name = "Heading",
		Text = "",
		css = HEAD_CSS,
		kind = "display",
		Position = UDim2.fromOffset(PAD_X, PAD_Y),
		Size = UDim2.fromOffset(CONTENT_WIDTH / 2, HEAD_HEIGHT),
		Parent = panel,
	})
	local hint = UIKit.podiumText({
		Name = "Hint",
		Text = "",
		css = HINT_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Text2,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -PAD_X, 0, PAD_Y),
		Size = UDim2.fromOffset(CONTENT_WIDTH / 2, HEAD_HEIGHT),
		Parent = panel,
	})

	local skin = { name = "page", root = root }

	-- Cette méthode permet de créer le conteneur des lignes d'une catégorie dans le panneau lorsqu'elle est construite ;
	-- VISEUR (`preview`) commence par l'aperçu, ses lignes viennent dessous.
	function skin.category(categoryTitle: string, preview: boolean): SettingsRules.CategoryFrame
		local frame = UIKit.frame({
			Name = categoryTitle,
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(PAD_X, ROWS_TOP),
			Size = UDim2.new(0, CONTENT_WIDTH, 1, -(ROWS_TOP + PAD_Y)),
			Visible = false,
			Parent = panel,
		})
		return { frame = frame, width = CONTENT_WIDTH, top = if preview then PREVIEW.Y + 18 else 0 }
	end

	-- Cette méthode permet de donner le haut d'une ligne de rang `index` (0 en tête) lorsqu'elle est posée ou déplacée.
	function skin.rowY(category: SettingsRules.CategoryFrame, index: number): number
		return category.top + index * ROW_HEIGHT
	end

	-- Cette méthode permet de créer une ligne vide (nom en Roboto Condensed 700 24, filet blanc à 8 % en bas) lorsqu'un
	-- réglage est ajouté.
	function skin.row(category: SettingsRules.CategoryFrame, index: number, name: string): (Frame, TextLabel)
		local row = UIKit.frame({
			Name = name,
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, skin.rowY(category, index)),
			Size = UDim2.fromOffset(category.width, ROW_HEIGHT),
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
			Size = UDim2.new(0, LABEL_WIDTH, 1, 0),
			Parent = row,
		})
		return row, label
	end

	-- Cette méthode permet de dessiner un curseur (rail blanc à 18 % incliné de 20°, partie remplie en jaune, poignée
	-- blanche cernée d'encre, valeur Oswald 30 éditable) lorsqu'un réglage à curseur est ajouté.
	function skin.slider(row: Frame, _label: TextLabel): SettingsRules.SliderParts
		local track = UIKit.frame({
			Name = "Rail",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, RAIL_X, 0.5, 0),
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
			Position = UDim2.new(0, RAIL_X - HIT_MARGIN, 0.5, 0),
			Size = UDim2.fromOffset(RAIL_WIDTH + 2 * HIT_MARGIN, ROW_HEIGHT - 12),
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
			Size = UDim2.fromOffset(CONTENT_WIDTH - LABEL_WIDTH, KEY_HEIGHT),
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
		page.onHide(function()
			change.TextColor3 = PC.Text2
		end)
		return cap, change, refusal
	end

	-- Cette méthode permet de dessiner un choix fermé lorsqu'un réglage à choix est ajouté : « ‹ VALEUR › » (boutons
	-- fantômes inclinés, valeur Oswald 26 en blanc, en gris si elle est coupée, dans sa teinte pour une couleur), ou une
	-- keycap + CHANGER qui passe à l'option suivante (`keycap`, gestes de molette de TOUCHES). Renvoie de quoi afficher
	-- l'option `index`.
	function skin.picker(
		row: Frame,
		options: { SettingsRules.PickerOption },
		_width: number?,
		keycap: boolean,
		onStep: (number) -> ()
	): (number) -> ()
		if keycap then
			local cap = keyGroup(row, function()
				onStep(1)
			end)
			return function(index: number)
				Locale.apply(cap, options[index].label)
			end
		end
		local group = UIKit.frame({
			Name = "Picker",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			Size = UDim2.fromOffset(2 * (ARROW + CHOICE_GAP) + CHOICE_WIDTH, ARROW),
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
			page.onHide(reset)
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
			local option = options[index]
			Locale.apply(value, option.label)
			value.TextColor3 = option.color or (if SettingsRules.isOffValue(option.value) then PC.Text2 else PC.Text)
		end
	end

	-- Cette méthode permet de dessiner une touche réglable (keycap + CHANGER, jaune pendant la saisie, refus en rouge à
	-- sa gauche) lorsqu'une ligne de touche est ajoutée.
	function skin.key(row: Frame, text: string, onClick: () -> ()): SettingsRules.KeyParts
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

	-- Cette méthode permet de poser l'aperçu du viseur (cases CLAIR et SOMBRE côte à côte) en tête de VISEUR ; renvoie
	-- les deux points centraux où le viseur se dessine.
	function skin.preview(category: SettingsRules.CategoryFrame): { Frame }
		local centers = {}
		for i, entry in PREVIEW_PANES do
			local pane = UIKit.frame({
				Name = entry.name,
				BackgroundColor3 = entry.background,
				Position = UDim2.fromOffset((i - 1) * (PREVIEW.X + PREVIEW_GAP), 0),
				Size = UDim2.fromOffset(PREVIEW.X, PREVIEW.Y),
				ClipsDescendants = true,
				Parent = category.frame,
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
			centers[i] = UIKit.frame({
				Name = "Center",
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(0, 0),
				Parent = pane,
			})
		end
		return centers
	end

	local countLabels: { [number]: TextLabel } = {}

	-- Cette méthode permet de poser une ligne par catégorie dans la colonne (ordre de la maquette) lorsque toutes sont
	-- créées ; la fonction renvoyée marque la catégorie ouverte (fond jaune, filet d'encre) et écrit son titre et son
	-- aide en tête du panneau.
	function skin.tabs(titles: { string }, onSelect: (number) -> ()): (number, string?) -> ()
		local rows: { [number]: PodiumPage.ListRow } = {}
		for order, index in SettingsRules.order(titles) do
			local row = PodiumPage.listRow(page, {
				name = titles[index],
				top = PodiumPage.ListTop + (order - 1) * CAT_PITCH,
				height = CAT_HEIGHT,
				css = CAT_NAME_CSS,
			})
			rows[index] = row
			countLabels[index] = row.sub
			row.hit.Activated:Connect(function()
				onSelect(index)
			end)
		end
		return function(index: number, hintText: string?)
			for i, row in rows do
				row.setActive(i == index)
			end
			Locale.apply(heading, titles[index] or "")
			if hintText then
				Locale.apply(hint, hintText)
			else
				hint.Text = ""
			end
		end
	end

	-- Cette méthode permet d'écrire le compte d'options d'une catégorie (« 3 options ») lorsque ses lignes sont posées ou
	-- qu'une ligne apparaît ou disparaît (TOUCHES suit les armes équipées).
	function skin.setCount(index: number, count: number)
		local label = countLabels[index]
		if label then
			local template, args = SettingsRules.countText(count)
			Locale.apply(label, template, args)
		end
	end

	-- Cette méthode permet de poser RÉTABLIR (bouton fantôme incliné) en bas de la colonne lorsque l'écran est construit ;
	-- pas de RETOUR : on quitte la page par la barre du haut (JOUER ramène au lobby), la touche du menu ou Échap.
	function skin.actions(onReset: () -> (), _onBack: () -> ())
		local reset = PodiumPage.button(page, column, "ghost", "RÉTABLIR", {
			css = RESET_CSS,
			height = RESET_HEIGHT,
			pad = RESET_PAD,
			anchor = Vector2.new(0, 1),
			position = UDim2.fromScale(0, 1),
		})
		reset.hit.Activated:Connect(onReset)
	end

	skin.show = page.show
	skin.hide = page.hide
	return skin :: any
end

return SettingsPodium
