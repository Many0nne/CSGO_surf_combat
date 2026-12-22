-- Habillage des Réglages ouverts depuis le menu en partie (InGameMenu, #157, touche P), charte « Podium » (maquette
-- M-Reglages-Partie, docs/ui.md « Menu en partie et ses Réglages (charte Podium) ») : surcouche qui laisse voir la
-- partie autour, sur le voile du menu en partie ; panneau d'encre à 90 % de 1380 x 900 centré sous le chrono, filet
-- jaune en haut ; titre RÉGLAGES et catégories en onglets inclinés à sa droite ; lignes de 69 px (SettingsRows, mêmes
-- contrôles que la page du menu principal) ; aperçu du viseur à droite des lignes de VISEUR ; en bas, « LA PARTIE
-- CONTINUE PENDANT LES RÉGLAGES », RÉTABLIR et RETOUR. La logique (valeurs, enregistrement, saisie des touches) est dans
-- SettingsMenu ; ce module ne fait que dessiner (SettingsRules.Skin).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("UITheme"))
local PodiumPage = require(script.Parent.PodiumPage)
local SettingsRows = require(script.Parent.SettingsRows)
local SettingsRules = require(script.Parent.SettingsRules)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local SettingsModal = {}

-- Cotes de la maquette (px à 1080p, M-Reglages-Partie.html) : panneau x 270 à 1650, y 144 à 1044, soit centré à
-- l'horizontale et 54 px sous le centre de l'écran (place du chrono au-dessus)
local PANEL_SIZE = Vector2.new(1380, 900)
local PANEL_DROP = 54
local PANEL_TRANSPARENCY = 0.1 -- encre à 90 %
local BORDER = 6 -- filet jaune du haut
local PAD_X = 42
local PAD_Y = 33
local HEAD_TOP = BORDER + PAD_Y
local HEAD_CSS = 45
local HEAD_HEIGHT = 67 -- interligne normal d'Oswald à 45 px (1,48) : hauteur de la rangée du haut
local SECTION_GAP = 21
-- Onglets des catégories : 30 px après le titre, 45 px de haut, 15 px de marge, 6 px d'écart, Oswald 600 20
local TAB_GAP_AFTER_TITLE = 30
local TAB_HEIGHT = 45
local TAB_PAD = 15
local TAB_GAP = 6
local TAB_CSS = 20
local TAB_HOVER = Color3.fromRGB(34, 37, 46) -- #22252E, survol des lignes Podium
-- Lignes : 69 px, sur toute la largeur du contenu ; VISEUR laisse à droite l'aperçu (255 px + 42 d'écart)
local ROWS_TOP = HEAD_TOP + HEAD_HEIGHT + SECTION_GAP
local CONTENT_WIDTH = PANEL_SIZE.X - 2 * PAD_X -- 1296
local ROW_HEIGHT = 69
local LABEL_WIDTH = 560
local PREVIEW = Vector2.new(255, 180)
local PREVIEW_GAP_X = 42
local PREVIEW_GAP = 15
-- Pied : boutons de 66 px (Oswald 24, 42 px de marge, 24 d'écart), note à gauche en Roboto 700 18
local FOOT_HEIGHT = 66
local FOOT_CSS = 24
local FOOT_PAD = 42
local FOOT_GAP = 24
local NOTE_CSS = 18
local ROWS_HEIGHT = PANEL_SIZE.Y - ROWS_TOP - (SECTION_GAP + FOOT_HEIGHT + PAD_Y)

-- Cette méthode permet de construire l'habillage de la surcouche (ScreenGui DisplayOrder 3, au-dessus du voile du menu
-- en partie) lorsque SettingsMenu s'initialise.
function SettingsModal.new(): SettingsRules.Skin
	local surface = PodiumPage.overlay("SettingsMenu", 3)
	local panel = UIKit.frame({
		Name = "Panel",
		Active = true,
		BackgroundColor3 = PC.Ink,
		BackgroundTransparency = PANEL_TRANSPARENCY,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, PANEL_DROP),
		Size = UDim2.fromOffset(PANEL_SIZE.X, PANEL_SIZE.Y),
		Parent = surface.root,
	})
	UIKit.frame({
		Name = "Border",
		BackgroundColor3 = PC.Signal,
		Size = UDim2.new(1, 0, 0, BORDER),
		Parent = panel,
	})
	local title = UIKit.podiumText({
		Name = "Title",
		Text = "RÉGLAGES",
		css = HEAD_CSS,
		kind = "display",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(PAD_X, HEAD_TOP + HEAD_HEIGHT / 2),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, HEAD_HEIGHT),
		Parent = panel,
	})
	local tabBar = UIKit.frame({
		Name = "Tabs",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(PAD_X, HEAD_TOP + HEAD_HEIGHT / 2),
		Size = UDim2.fromOffset(CONTENT_WIDTH, TAB_HEIGHT),
		Parent = panel,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, TAB_GAP),
		Parent = tabBar,
	})
	-- Les onglets suivent la largeur du titre (langue)
	UIKit.fitWidth(
		UIKit.frame({ Name = "TitleWidth", BackgroundTransparency = 1, Parent = panel }),
		title,
		0,
		function(width: number)
			tabBar.Position = UDim2.fromOffset(PAD_X + width + TAB_GAP_AFTER_TITLE, HEAD_TOP + HEAD_HEIGHT / 2)
		end
	)

	local skin = { name = "modal", root = surface.root }

	-- Cette méthode permet de créer le conteneur des lignes d'une catégorie sous les onglets lorsqu'elle est construite ;
	-- VISEUR (`preview`) laisse la place de l'aperçu à droite.
	function skin.category(categoryTitle: string, preview: boolean): SettingsRules.CategoryFrame
		local frame = UIKit.frame({
			Name = categoryTitle,
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(PAD_X, ROWS_TOP),
			Size = UDim2.fromOffset(CONTENT_WIDTH, ROWS_HEIGHT),
			Visible = false,
			Parent = panel,
		})
		local width = if preview then CONTENT_WIDTH - PREVIEW_GAP_X - PREVIEW.X else CONTENT_WIDTH
		return { frame = frame, width = width, top = 0 }
	end

	local rows = SettingsRows.new(surface, { rowHeight = ROW_HEIGHT, labelWidth = LABEL_WIDTH })
	skin.rowY = rows.rowY
	skin.row = rows.row
	skin.slider = rows.slider
	skin.picker = rows.picker
	skin.key = rows.key

	-- Cette méthode permet de poser l'aperçu du viseur (cases CLAIR et SOMBRE l'une sous l'autre) à droite des lignes de
	-- VISEUR ; renvoie les deux points centraux où le viseur se dessine.
	function skin.preview(category: SettingsRules.CategoryFrame): { Frame }
		local centers = {}
		local x = category.width + PREVIEW_GAP_X
		for i in SettingsRows.PreviewPanes do
			local y = (i - 1) * (PREVIEW.Y + PREVIEW_GAP)
			centers[i] = rows.previewPane(category.frame, i, UDim2.fromOffset(x, y), PREVIEW)
		end
		return centers
	end

	-- Cette méthode permet de poser un onglet incliné de catégorie (au repos sur `Card` à texte blanc, ouvert en jaune à
	-- texte d'encre, survol `#22252E`) lorsque les catégories sont posées ; renvoie de quoi le marquer ouvert.
	local function tab(name: string, order: number, onClick: () -> ()): (boolean) -> ()
		local active = false
		local box, fill = UIKit.slant({
			Name = name,
			Color = PC.Card,
			Size = UDim2.fromOffset(2 * TAB_PAD, TAB_HEIGHT),
			LayoutOrder = order,
			Parent = tabBar,
		})
		local label = UIKit.podiumText({
			Name = "Label",
			Text = name,
			css = TAB_CSS,
			kind = "display",
			FontFace = PF.DisplaySemi,
			TextXAlignment = Enum.TextXAlignment.Center,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, TAB_HEIGHT),
			ZIndex = 2,
			Parent = box,
		})
		UIKit.fitWidth(box, label, 2 * TAB_PAD)
		-- Cette méthode permet de peindre l'onglet selon son état (ouvert, survolé) lorsqu'il change.
		local function paint(hovered: boolean)
			fill.BackgroundColor3 = if active
				then (if hovered then PC.SignalHover else PC.Signal)
				else (if hovered then TAB_HOVER else PC.Card)
			label.TextColor3 = if active then PC.Ink else PC.Text
		end
		local hit = PodiumPage.hitButton(box)
		hit.MouseEnter:Connect(function()
			paint(true)
		end)
		hit.MouseLeave:Connect(function()
			paint(false)
		end)
		hit.Activated:Connect(onClick)
		surface.onHide(function()
			paint(false)
		end)
		return function(value: boolean)
			active = value
			paint(false)
		end
	end

	-- Cette méthode permet de poser un onglet par catégorie à droite du titre (ordre de la maquette) lorsque toutes sont
	-- créées ; la fonction renvoyée marque l'onglet ouvert (l'aide de la page du menu principal n'existe pas ici).
	function skin.tabs(titles: { string }, onSelect: (number) -> ()): (number, string?) -> ()
		local marks: { [number]: (boolean) -> () } = {}
		for order, index in SettingsRules.order(titles) do
			marks[index] = tab(titles[index], order, function()
				onSelect(index)
			end)
		end
		return function(index: number, _hint: string?)
			for i, mark in marks do
				mark(i == index)
			end
		end
	end

	-- Cette méthode permet d'ignorer le compte d'options lorsqu'il change : les onglets ne l'affichent pas.
	function skin.setCount(_index: number, _count: number) end

	-- Cette méthode permet de poser la note et les actions du pied (RÉTABLIR en fantôme, RETOUR en jaune, à droite)
	-- lorsque l'écran est construit.
	function skin.actions(onReset: () -> (), onBack: () -> ())
		local note = UIKit.podiumText({
			Name = "Note",
			Text = "LA PARTIE CONTINUE PENDANT LES RÉGLAGES",
			css = NOTE_CSS,
			FontFace = PF.BodyBold,
			TextColor3 = PC.Text2,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, PAD_X, 1, -PAD_Y),
			Size = UDim2.fromOffset(CONTENT_WIDTH / 2, FOOT_HEIGHT),
			Parent = panel,
		})
		note.TextYAlignment = Enum.TextYAlignment.Center
		local foot = UIKit.frame({
			Name = "Actions",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -PAD_X, 1, -PAD_Y),
			Size = UDim2.fromOffset(CONTENT_WIDTH / 2, FOOT_HEIGHT),
			Parent = panel,
		})
		UIKit.create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, FOOT_GAP),
			Parent = foot,
		})
		local reset = PodiumPage.button(surface, foot, "ghost", "RÉTABLIR", {
			css = FOOT_CSS,
			height = FOOT_HEIGHT,
			pad = FOOT_PAD,
		})
		reset.frame.LayoutOrder = 1
		reset.hit.Activated:Connect(onReset)
		local back = PodiumPage.button(surface, foot, "primary", "RETOUR", {
			css = FOOT_CSS,
			height = FOOT_HEIGHT,
			pad = FOOT_PAD,
		})
		back.frame.LayoutOrder = 2
		back.hit.Activated:Connect(onBack)
	end

	skin.show = surface.show
	skin.hide = surface.hide
	return skin :: any
end

return SettingsModal
