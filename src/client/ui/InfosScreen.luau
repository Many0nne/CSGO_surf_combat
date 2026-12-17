-- Infos, refait en #772 étape 4 (docs/ui.md « Réglages, Infos, Apprendre, Feedback » ; images
-- docs/ui/refonte/ecrans/Infos.png, Infos-Credits.png, Infos-APropos.png ; cotes sources/Infos.dc.html). Page à lire
-- (ReadingPage) : onglets Commandes, Crédits, À propos dans la colonne de gauche, titre en capitales. Commandes : deux
-- colonnes de six cases « touche en boîte os → action », sans défilement, ordre fixe (InfosRules.commandGrid, touches lues
-- dans KeyBindings et les réglages) ; une case sans touche reste vide, la grille ne se décale pas. Dessous, la phrase
-- dont le lien ouvre Réglages. À propos : l'adresse du Discord dans son bloc, sélectionnable pour la copier. Pas de
-- RETOUR : la barre du haut suffit. L'explication du surf et sa démo sont dans Apprendre (LearnScreen).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local LocalSettings = require(script.Parent.Parent.systems.settings.LocalSettings)
local InfosContext = require(script.Parent.InfosContext)
local InfosRules = require(script.Parent.InfosRules)
local ReadingPage = require(script.Parent.ReadingPage)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local TS = UITheme.TextSize
local L = ReadingPage.L

local InfosScreen = {}

local TABS = { "Commandes", "Crédits", "À propos" }
local CREDITS = "Physique inspirée du Source SDK (surf de CS:GO)."
local ABOUT = "Envie de donner ton avis ou de filer un coup de main ? Rejoins le Discord :"
local DISCORD = "discord.gg/ZwWrnVG2ar"
local FOOTER = "Les touches des armes, la molette, le HUD et l'auto-bhop se changent dans"

-- Cotes en px de maquette (sources/Infos.dc.html)
-- stylua: ignore
local G = {
	ColumnGap   = 40,  -- entre les deux colonnes de la grille
	CellHeight  = 60,
	KeyColumn   = 132, -- largeur réservée à la touche
	KeyHeight   = 36,
	KeyMin      = 40,
	KeyPadding  = 10,
	FooterGap   = 18,  -- phrase de pied, 18 px sous la grille, ligne de 26
	FooterLine  = 26,
	FooterSpace = 6,   -- largeur d'une espace avant le lien
	PhraseLine  = 30,  -- Crédits, À propos : phrase de 20 px, ligne de 30
	PhraseWidth = 640,
	LinkGap     = 24,  -- À propos : bloc de l'adresse 24 px sous la phrase
	LinkPadX    = 20,
	LinkPadY    = 14,
	LinkLine    = 44,
}
local CELL_WIDTH = (L.MainWidth - G.ColumnGap) / 2

type Cell = { key: TextLabel, action: TextLabel }

local page: ReadingPage.Page
local column: ReadingPage.Column
local setTitle: (fr: string) -> ()
local sections: { Frame } = {}
local cells: { Cell } = {}
local selected = 1

-- Cette méthode permet de construire une case de la grille (filet en bas, touche en boîte os, action) lorsque l'onglet
-- Commandes est construit ; son texte est posé par `renderGrid`.
local function buildCell(parent: Frame, index: number): Cell
	local col = if index > InfosRules.GRID_ROWS then 1 else 0
	local rowIndex = (index - 1) % InfosRules.GRID_ROWS
	local cell = UIKit.frame({
		Name = "Cell" .. index,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(col * (CELL_WIDTH + G.ColumnGap), rowIndex * G.CellHeight),
		Size = UDim2.fromOffset(CELL_WIDTH, G.CellHeight),
		Parent = parent,
	})
	UIKit.frame({
		Name = "Rule",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = UITheme.Surface.Divider,
		Parent = cell,
	})
	local key = UIKit.text({
		Name = "Key",
		FontFace = F.BodyBold,
		TextSize = TS.Label,
		TextColor3 = C.Ground,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(G.KeyMin, G.KeyHeight),
		Parent = cell,
	})
	UIKit.padding(key, 0, G.KeyPadding, 0, G.KeyPadding)
	local action = UIKit.text({
		Name = "Action",
		FontFace = F.BodySemi,
		TextSize = TS.Label,
		TextColor3 = C.Bone,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(G.KeyColumn, 0),
		Size = UDim2.new(1, -G.KeyColumn, 1, 0),
		Parent = cell,
	})
	return { key = key, action = action }
end

-- Cette méthode permet de remplir la grille de Commandes avec les touches du joueur lorsque l'écran s'ouvre ou que ses
-- touches changent ; une case sans touche reste vide.
local function renderGrid()
	local grid = InfosRules.commandGrid(InfosContext.compose())
	for index, cell in cells do
		local entry = grid[index]
		cell.key.Visible = entry ~= nil
		cell.action.Visible = entry ~= nil
		if entry then
			-- Libellé de touche français (Espace, Clic gauche…) ou lettre du clavier du joueur, traduit à l'affichage
			InfosContext.apply(cell.key, entry.key, entry.keyArgs)
			Locale.apply(cell.action, entry.action)
		end
	end
end

-- Cette méthode permet de construire la phrase de pied de Commandes (TextSoft) dont « Réglages », souligné en os, ouvre
-- les Réglages, lorsque l'onglet est construit.
local function buildFooter(parent: Frame, onSettings: () -> ())
	local footer = UIKit.frame({
		Name = "Footer",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, InfosRules.GRID_ROWS * G.CellHeight + G.FooterGap),
		Size = UDim2.fromOffset(L.MainWidth, G.FooterLine),
		Parent = parent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = footer,
	})
	-- Espace entre la phrase et le lien (le point, lui, colle au lien)
	UIKit.frame({
		Name = "Space",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(G.FooterSpace, G.FooterLine),
		LayoutOrder = 1,
		Parent = footer,
	})
	local textProps = {
		FontFace = F.Body,
		TextSize = TS.Phrase,
		TextColor3 = C.TextSoft,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, G.FooterLine),
		Parent = footer,
	}
	local lead = UIKit.text(textProps)
	lead.Name = "Lead"
	lead.LayoutOrder = 0
	Locale.apply(lead, FOOTER)
	local link = UIKit.button({
		Name = "SettingsLink",
		Text = "",
		FontFace = F.Body,
		TextSize = TS.Phrase,
		TextColor3 = C.Bone,
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, G.FooterLine),
		LayoutOrder = 2,
		Parent = footer,
	})
	Locale.apply(link, "Réglages")
	UIKit.frame({
		Name = "Underline",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -2),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = C.Bone,
		Parent = link,
	})
	UIKit.setFocusRing(link)
	link.Activated:Connect(onSettings)
	local dot = UIKit.text(textProps)
	dot.Name = "Dot"
	dot.Text = "."
	dot.LayoutOrder = 3
end

-- Cette méthode permet de créer le conteneur d'un onglet (sous le titre, masqué tant qu'il n'est pas ouvert) lorsque
-- l'écran est construit.
local function addSection(block: Frame, index: number): Frame
	local section = UIKit.frame({
		Name = TABS[index],
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.MainX, L.RowsY),
		Size = UDim2.fromOffset(L.MainWidth, L.ButtonsY - L.RowsY),
		Visible = false,
		Parent = block,
	})
	sections[index] = section
	return section
end

-- Cette méthode permet de poser une phrase (BodySemi 20, os) en tête d'un onglet de texte lorsqu'il est construit.
local function addPhrase(section: Frame, text: string, width: number): TextLabel
	local phrase = UIKit.text({
		Name = "Phrase",
		FontFace = F.BodySemi,
		TextSize = TS.PhraseMax,
		TextColor3 = C.Bone,
		TextWrapped = true,
		Size = UDim2.fromOffset(width, G.PhraseLine),
		Parent = section,
	})
	Locale.apply(phrase, text)
	return phrase
end

-- Cette méthode permet de construire l'onglet À propos (phrase, puis l'adresse du Discord en Display 34 dans un bloc
-- voilé, sélectionnable au clavier ou à la souris pour la copier) lorsque l'écran est construit.
local function buildAbout(section: Frame)
	addPhrase(section, ABOUT, L.MainWidth)
	local box = UIKit.frame({
		Name = "Discord",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = UITheme.Surface.Panel,
		Position = UDim2.fromOffset(0, G.PhraseLine + G.LinkGap),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, G.LinkLine + 2 * G.LinkPadY),
		Parent = section,
	})
	UIKit.padding(box, G.LinkPadY, G.LinkPadX, G.LinkPadY, G.LinkPadX)
	-- Champ en lecture seule : le texte se sélectionne et se copie, il ne se modifie pas
	UIKit.create("TextBox", {
		Name = "Address",
		Text = DISCORD,
		TextEditable = false,
		ClearTextOnFocus = false,
		FontFace = F.Display,
		TextSize = TS.FigureMax,
		TextColor3 = C.Bone,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, G.LinkLine),
		Parent = box,
	})
end

-- Cette méthode permet d'ouvrir un onglet (catégorie en aplat os, titre, contenu) lorsque le joueur le choisit ou rouvre
-- l'écran ; Commandes est recomposé avec les touches du moment.
local function selectTab(index: number)
	selected = index
	column.setActive(index)
	setTitle(TABS[index])
	for i, section in sections do
		section.Visible = i == index
	end
	if index == 1 then
		renderGrid()
	end
end

-- Cette méthode permet de construire l'écran, ses onglets et leur contenu lorsque le client démarre ; `onSettings`
-- ouvre les Réglages (lien de la phrase de Commandes).
function InfosScreen.init(onSettings: () -> ())
	page = ReadingPage.new("InfosScreen", 2)
	local block = page.block
	column = ReadingPage.column(block, TABS, selectTab)
	local _, titleSetter = ReadingPage.title(block, UDim2.fromOffset(L.MainX, L.TitleY), L.MainWidth)
	setTitle = titleSetter

	local commands = addSection(block, 1)
	for index = 1, #InfosRules.GRID_ORDER do
		cells[index] = buildCell(commands, index)
	end
	buildFooter(commands, onSettings)
	addPhrase(addSection(block, 2), CREDITS, L.MainWidth)
	local about = addSection(block, 3)
	about.Size = UDim2.fromOffset(G.PhraseWidth, L.ButtonsY - L.RowsY)
	buildAbout(about)

	-- Touches d'armes, molette ou touche du HUD changées dans Réglages : la grille se recompose
	local initial = LocalSettings.get()
	local shownSlotKeys, shownWheel, shownHudKey = table.concat(initial.slotKeys, ","), initial.wheel, initial.hudKey
	LocalSettings.onChanged(function(settings)
		local slotKeys = table.concat(settings.slotKeys, ",")
		if slotKeys == shownSlotKeys and settings.wheel == shownWheel and settings.hudKey == shownHudKey then
			return
		end
		shownSlotKeys, shownWheel, shownHudKey = slotKeys, settings.wheel, settings.hudKey
		if page.isShown() and selected == 1 then
			renderGrid()
		end
	end)

	selectTab(1)
end

-- Cette méthode permet d'ouvrir l'écran sur le dernier onglet consulté lorsque le joueur choisit Infos.
function InfosScreen.show()
	if not page or page.isShown() then
		return
	end
	selectTab(selected)
	page.show()
end

-- Cette méthode permet de masquer l'écran lorsque le joueur le quitte ou que la partie démarre.
function InfosScreen.hide()
	if page and page.isShown() then
		page.hide()
	end
end

return InfosScreen
