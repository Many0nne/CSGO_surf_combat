-- Habillage des Réglages du menu principal, charte « Podium » (maquette H-Reglages, docs/ui.md « Réglages (charte
-- Podium) ») : fond d'encre opaque ; colonne à gauche (RÉGLAGES · Enregistré aussitôt, une ligne par catégorie avec son
-- compte d'options, la catégorie ouverte en jaune, RÉTABLIR en bas) ; grand bloc violet rayé « RÉGLAGES » à droite,
-- panneau d'encre à coin coupé posé dessus : titre de la catégorie, aide, lignes de 72 px (SettingsRows : curseur à rail
-- incliné, choix « ‹ VALEUR › », touche en keycap + CHANGER). La logique (valeurs, enregistrement, saisie des touches)
-- est dans SettingsMenu ; ce module ne fait que dessiner (SettingsRules.Skin).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local PodiumPage = require(script.Parent.PodiumPage)
local SettingsRows = require(script.Parent.SettingsRows)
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
local LABEL_WIDTH = 375
-- Aperçu du viseur, au-dessus des lignes de VISEUR : deux cases de 225 x 99, 15 px d'écart, libellé en haut à gauche
local PREVIEW = Vector2.new(225, 99)
local PREVIEW_GAP = 15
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

	local rows = SettingsRows.new(page, { rowHeight = ROW_HEIGHT, labelWidth = LABEL_WIDTH })
	skin.rowY = rows.rowY
	skin.row = rows.row
	skin.slider = rows.slider
	skin.picker = rows.picker
	skin.key = rows.key

	-- Cette méthode permet de poser l'aperçu du viseur (cases CLAIR et SOMBRE côte à côte) en tête de VISEUR ; renvoie
	-- les deux points centraux où le viseur se dessine.
	function skin.preview(category: SettingsRules.CategoryFrame): { Frame }
		local centers = {}
		for i in SettingsRows.PreviewPanes do
			local x = (i - 1) * (PREVIEW.X + PREVIEW_GAP)
			centers[i] = rows.previewPane(category.frame, i, UDim2.fromOffset(x, 0), PREVIEW)
		end
		return centers
	end

	local countLabels: { [number]: TextLabel } = {}

	-- Cette méthode permet de poser une ligne par catégorie dans la colonne (ordre de la maquette) lorsque toutes sont
	-- créées ; la fonction renvoyée marque la catégorie ouverte (fond jaune, filet d'encre) et écrit son titre et son
	-- aide en tête du panneau.
	function skin.tabs(titles: { string }, onSelect: (number) -> ()): (number, string?) -> ()
		local listRows: { [number]: PodiumPage.ListRow } = {}
		for order, index in SettingsRules.order(titles) do
			local row = PodiumPage.listRow(page, {
				name = titles[index],
				top = PodiumPage.ListTop + (order - 1) * CAT_PITCH,
				height = CAT_HEIGHT,
				css = CAT_NAME_CSS,
			})
			listRows[index] = row
			countLabels[index] = row.sub
			row.hit.Activated:Connect(function()
				onSelect(index)
			end)
		end
		return function(index: number, hintText: string?)
			for i, row in listRows do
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
