-- Habillage des Réglages ouverts depuis le menu en partie (InGameMenu, #157, touche P) : présentation d'avant la charte
-- Podium, gardée telle quelle tant que le menu en partie n'est pas refait (maquette M-Reglages-Partie). MenuPage : bloc
-- centré de 780 px sur un voile, titre, catégories en onglets en boîte (#308), lignes de 46 px sur toute la largeur du
-- bloc (nom, contrôle, valeur os à ombre, filet), RÉTABLIR et RETOUR en bas au centre. La logique (valeurs,
-- enregistrement, saisie des touches) est dans SettingsMenu ; ce module ne fait que dessiner (SettingsRules.Skin).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local MenuPage = require(script.Parent.MenuPage)
local MenuShot = require(script.Parent.MenuShot)
local SettingsRules = require(script.Parent.SettingsRules)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local Motion = UITheme.Motion

local SettingsModal = {}

-- Lignes sous les onglets (px à 720 de haut), sur toute la largeur du bloc ; celles de VISEUR laissent à droite la
-- place de l'aperçu
local ROWS_TOP = MenuPage.ContentTop
local ROW_WIDTH = MenuPage.BlockWidth
local ROW_HEIGHT = 46 -- 9 lignes au plus avant les actions (MenuPage.ContentBottom)
local NAME_WIDTH = 246
local VALUE_WIDTH = 70
local VALUE_SIZE = 26
local VALUE_SHADOW = 3
local PICK_WIDTH = 120
-- Ombre des icônes de molette (#254) : 1 px, à 2 ou 3 px (ombre des valeurs) le chevron se lisait en double
local ICON_SHADOW = 1
-- Aperçu du viseur (#251), à droite des lignes : deux cases, fond clair et fond sombre, viseur à sa vraie taille en px
local PREVIEW_GAP_X = 24 -- px entre les lignes et l'aperçu
local PREVIEW_SIZE = 100 -- 75 px à l'échelle minimale (0,75) : le plus grand viseur (36 px du centre) y tient
local PREVIEW_GAP = 6
local PREVIEW_LIGHT = Color3.fromRGB(222, 214, 200) -- sable clair, comme un ciel ou une rampe éclairée
local PREVIEW_DARK = Color3.fromRGB(28, 30, 34) -- mur ou sol dans l'ombre

-- Cette méthode permet de doubler la valeur d'une ligne d'une ombre noire décalée qui suit son texte lorsqu'elle est construite.
local function shadowValue(value: TextBox | TextLabel)
	local shadow = UIKit.text({
		Name = value.Name .. "Shadow",
		Text = value.Text,
		FontFace = value.FontFace,
		TextSize = value.TextSize,
		TextColor3 = C.Black,
		TextTransparency = 0.35,
		TextXAlignment = value.TextXAlignment,
		AnchorPoint = value.AnchorPoint,
		Position = value.Position + UDim2.fromOffset(VALUE_SHADOW, VALUE_SHADOW),
		Size = value.Size,
		ZIndex = value.ZIndex - 1,
		Parent = value.Parent,
	})
	value:GetPropertyChangedSignal("Text"):Connect(function()
		shadow.Text = value.Text
	end)
end

-- Cette méthode permet de remplacer le texte d'un choix et de son ombre lorsque la touche affichée change ; le texte
-- (« APPUIE… », nom de touche) est traduit et suit la langue.
local function setChoiceText(choice: MenuShot.Choice, text: string)
	for _, child in choice.button:GetChildren() do
		if child:IsA("TextLabel") then
			Locale.apply(child, text)
		end
	end
end

-- Cette méthode permet de construire l'habillage de la surcouche (page MenuPage, DisplayOrder 3, au-dessus du voile du
-- menu en partie) lorsque SettingsMenu s'initialise.
function SettingsModal.new(): SettingsRules.Skin
	local page = MenuPage.new("SettingsMenu", 3, "RÉGLAGES")
	local block = page.block
	local skin = { name = "modal", root = page.group.Parent :: Frame }

	-- Cette méthode permet de créer le conteneur des lignes d'une catégorie sous les onglets lorsqu'elle est construite ;
	-- VISEUR (`preview`) laisse la place de l'aperçu à droite.
	function skin.category(title: string, preview: boolean): SettingsRules.CategoryFrame
		local frame = UIKit.frame({
			Name = title,
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, ROWS_TOP),
			Size = UDim2.new(0, ROW_WIDTH, 1, -ROWS_TOP),
			Visible = false,
			Parent = block,
		})
		local width = if preview then ROW_WIDTH - PREVIEW_GAP_X - PREVIEW_SIZE else ROW_WIDTH
		return { frame = frame, width = width, top = 0 }
	end

	-- Cette méthode permet de donner le haut d'une ligne de rang `index` (0 en tête) lorsqu'elle est posée ou déplacée.
	function skin.rowY(category: SettingsRules.CategoryFrame, index: number): number
		return category.top + index * ROW_HEIGHT
	end

	-- Cette méthode permet de créer une ligne vide (nom à gauche, filet en bas) lorsqu'un réglage est ajouté.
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
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = C.Bone,
			BackgroundTransparency = 0.88,
			Parent = row,
		})
		local label = UIKit.text({
			Name = "Name",
			Text = name,
			FontFace = F.DisplayMedium,
			TextSize = 22,
			TextColor3 = C.Bone,
			Size = UDim2.new(0, NAME_WIDTH, 1, 0),
			Parent = row,
		})
		return row, label
	end

	-- Cette méthode permet de dessiner un curseur (trace, traînée ambrée, poignée en pastille os, valeur éditable à
	-- ombre) lorsqu'un réglage à curseur est ajouté ; survol : poignée agrandie et rouge d'impact.
	function skin.slider(row: Frame, label: TextLabel): SettingsRules.SliderParts
		local valueBox = UIKit.create("TextBox", {
			Name = "Value",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			Size = UDim2.fromOffset(VALUE_WIDTH, 36),
			BackgroundTransparency = 1,
			FontFace = F.Display,
			TextSize = VALUE_SIZE,
			TextColor3 = C.Bone,
			TextXAlignment = Enum.TextXAlignment.Right,
			ClearTextOnFocus = false,
			Text = "",
			ZIndex = 2,
			Parent = row,
		})
		shadowValue(valueBox)
		local underline = UIKit.frame({
			Name = "Underline",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = C.Accent,
			BackgroundTransparency = 1,
			Parent = valueBox,
		})
		valueBox.Focused:Connect(function()
			UIKit.tween(underline, Motion.Hover, { BackgroundTransparency = 0 })
		end)
		valueBox.FocusLost:Connect(function()
			UIKit.tween(underline, Motion.Hover, { BackgroundTransparency = 1 })
		end)
		local hit = UIKit.button({
			Name = "Track",
			Text = "",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, NAME_WIDTH + 10, 0.5, 0),
			Size = UDim2.new(1, -(NAME_WIDTH + 10 + VALUE_WIDTH + 16), 0, 34),
			BackgroundTransparency = 1,
			Parent = row,
		})
		local track = UIKit.frame({
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5),
			Size = UDim2.new(1, 0, 0, 3),
			BackgroundColor3 = C.Bone,
			BackgroundTransparency = 0.65,
			Parent = hit,
		})
		local fill = UIKit.frame({ Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.Accent, Parent = track })
		local handle = UIKit.frame({
			Name = "Handle",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(14, 14),
			BackgroundColor3 = C.Bone,
			ZIndex = 2,
			Parent = track,
		})
		UIKit.create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = handle })
		UIKit.stroke(handle, C.Black, 1.5)
		local handleScale = UIKit.create("UIScale", { Parent = handle })
		UIKit.hover(hit, handleScale, { Scale = 1 }, { Scale = 1.25 })
		UIKit.hover(hit, handle, { BackgroundColor3 = C.Bone }, { BackgroundColor3 = C.HitRed })
		UIKit.hover(hit, label, { TextColor3 = C.Bone }, { TextColor3 = C.HitRed })
		return {
			hit = hit,
			track = track,
			valueBox = valueBox,
			paint = function(fraction: number)
				fill.Size = UDim2.fromScale(fraction, 1)
				handle.Position = UDim2.fromScale(fraction, 0.5)
			end,
		}
	end

	-- Cette méthode permet de dessiner un choix fermé « ‹ VALEUR › » (flèches en choix de texte, valeur os à ombre ou icône
	-- de molette, #254) lorsqu'un réglage à choix est ajouté ; renvoie de quoi afficher l'option `index`.
	function skin.picker(
		row: Frame,
		options: { SettingsRules.PickerOption },
		width: number?,
		_keycap: boolean,
		onStep: (number) -> ()
	): (number) -> ()
		local picker = UIKit.frame({
			Name = "Picker",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 36),
			Parent = row,
		})
		UIKit.create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = picker,
		})
		local holder = UIKit.frame({
			Name = "ValueHolder",
			BackgroundTransparency = 1,
			LayoutOrder = 2,
			Size = UDim2.fromOffset(width or PICK_WIDTH, 36),
			Parent = picker,
		})
		local value = UIKit.text({
			Name = "Value",
			FontFace = F.Display,
			TextSize = 22,
			TextColor3 = C.Bone,
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1),
			ZIndex = 2,
			Parent = holder,
		})
		shadowValue(value)
		-- Option dessinée (#254, gestes de molette) : icône os à ombre décalée à la place du libellé, gardé comme nom
		local icons: { [number]: Frame } = {}
		for i, option in options do
			if option.icon then
				local icon = UIKit.frame({
					Name = option.label,
					BackgroundTransparency = 1,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.fromOffset(UIKit.MouseIconSize.X, UIKit.MouseIconSize.Y),
					Visible = false,
					Parent = holder,
				})
				local kind: UIKit.MouseIconKind = option.icon :: any
				local shadow = UIKit.mouseIcon(icon, kind, C.Black, 0.35)
				shadow.Position = UDim2.fromOffset(ICON_SHADOW, ICON_SHADOW)
				shadow.ZIndex = 1
				UIKit.mouseIcon(icon, kind, C.Bone).ZIndex = 2
				icons[i] = icon
			end
		end
		for _, arrow in { { text = "‹", step = -1, order = 1 }, { text = "›", step = 1, order = 3 } } do
			local choice = page.choice({
				text = arrow.text,
				size = 22,
				layoutOrder = arrow.order,
				parent = picker,
				action = function()
					onStep(arrow.step)
				end,
			})
			UIKit.padding(choice.button :: any, 0, 8, 2, 8)
		end
		return function(index: number)
			local option = options[index]
			Locale.apply(value, if option.icon then "" else option.label)
			for i, icon in icons do
				icon.Visible = i == index
			end
			value.TextColor3 = option.color or C.Bone
		end
	end

	-- Cette méthode permet de dessiner une touche réglable (choix de texte à droite, refus en rouge d'impact à sa gauche)
	-- lorsqu'une ligne de touche est ajoutée.
	function skin.key(row: Frame, text: string, onClick: () -> ()): SettingsRules.KeyParts
		local hint = UIKit.text({
			Name = "Hint",
			Text = "",
			FontFace = F.DisplayMedium,
			TextSize = 17,
			TextColor3 = C.HitRed,
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -(VALUE_WIDTH + 50), 0.5, 0),
			Size = UDim2.fromOffset(180, 24),
			Parent = row,
		})
		local choice = page.choice({
			text = text,
			size = VALUE_SIZE,
			anchor = Vector2.new(1, 0.5),
			position = UDim2.fromScale(1, 0.5),
			parent = row,
			action = onClick,
		})
		return {
			setText = function(value: string)
				setChoiceText(choice, value)
			end,
			setSelected = choice.setSelected,
			setHint = function(value: string)
				if value == "" then
					hint.Text = ""
				else
					Locale.apply(hint, value)
				end
			end,
		}
	end

	-- Cette méthode permet de poser l'aperçu du viseur (une case claire, une case sombre, l'une sous l'autre) à droite
	-- des lignes de VISEUR ; renvoie les deux points centraux où le viseur se dessine.
	function skin.preview(category: SettingsRules.CategoryFrame): { Frame }
		local preview = UIKit.frame({
			Name = "Preview",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(category.width + PREVIEW_GAP_X, 0),
			Size = UDim2.fromOffset(PREVIEW_SIZE, 26 + PREVIEW_SIZE * 2 + PREVIEW_GAP),
			Parent = category.frame,
		})
		UIKit.accentLabel(preview, {
			Name = "Label",
			Text = "APERÇU",
			Size = UDim2.new(1, 0, 0, 20),
		})
		local centers = {}
		for i, background in { PREVIEW_LIGHT, PREVIEW_DARK } do
			local pane = UIKit.frame({
				Name = if i == 1 then "Light" else "Dark",
				Position = UDim2.fromOffset(0, 26 + (i - 1) * (PREVIEW_SIZE + PREVIEW_GAP)),
				Size = UDim2.fromOffset(PREVIEW_SIZE, PREVIEW_SIZE),
				BackgroundColor3 = background,
				ClipsDescendants = true,
				Parent = preview,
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

	-- Cette méthode permet de poser les onglets en boîte des catégories sous le titre lorsque toutes sont créées ; la
	-- fonction renvoyée marque l'onglet actif (l'aide de la Podium n'existe pas ici).
	function skin.tabs(titles: { string }, onSelect: (number) -> ()): (number, string?) -> ()
		local mark = page.tabs(titles, onSelect)
		return function(index: number, _hint: string?)
			mark(index)
		end
	end

	-- Cette méthode permet d'ignorer le compte d'options lorsqu'il change : les onglets en boîte ne l'affichent pas.
	function skin.setCount(_index: number, _count: number) end

	-- Cette méthode permet de poser RÉTABLIR puis RETOUR (action principale, en os vif) en bas au centre lorsque l'écran
	-- est construit.
	function skin.actions(onReset: () -> (), onBack: () -> ())
		page.action("RÉTABLIR", onReset)
		page.action("RETOUR", onBack).setSelected(true)
	end

	skin.show = page.show
	skin.hide = page.hide
	return skin :: any
end

return SettingsModal
