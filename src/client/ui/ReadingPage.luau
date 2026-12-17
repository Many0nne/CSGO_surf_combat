-- Gabarit des pages à lire de la refonte (#772, étape 4 ; docs/ui/refonte/SPEC.md sections 4, 5 et 6) : Réglages,
-- Infos, Apprendre, Feedback. Un ScreenGui sous la barre du haut du menu, avec le bloc de 1280 x 720 de la charte
-- (UIKit.menuBlock) posé devant le décor teinté et son voile uniforme à 0,62 (MenuDecor, posés par MainMenu ; en partie,
-- le voile du menu en partie). Briques communes : colonne de gauche des catégories (x = 40, y = 84, 248 px, choix de
-- 48 px à 6 px d'écart), titre de page en Display capitales (x = 328, y = 84, ligne de 64), ligne de réglage ou de
-- commande (filet os de 1 px en bas), boutons de bas de page à y = 632. Entrée en fondu avec 12 px de montée
-- (Motion.Enter), sortie en fondu (Motion.Exit), jamais de CanvasGroup.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local LobbyScreenRules = require(script.Parent.LobbyScreenRules)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local TS = UITheme.TextSize
local Motion = UITheme.Motion

local ReadingPage = {}

-- Cotes en px de maquette (bloc de 1280 x 720 ; sources/Reglages.dc.html, Infos, Apprendre, Feedback)
-- stylua: ignore
ReadingPage.L = {
	ColumnX     = 40,  -- colonne de gauche (catégories)
	ColumnY     = 84,
	ColumnWidth = 248,
	ColumnGap   = 6,
	MainX       = 328, -- zone principale
	MainWidth   = 912,
	TitleY      = 84,  -- titre de page, ligne de 64
	TitleHeight = 64,
	RowsY       = 164, -- premières lignes, 16 px sous le titre
	SimpleX     = 320, -- bloc des pages simples (Apprendre, Feedback)
	ButtonsY    = 632, -- boutons de bas de page
	ButtonGap   = 12,
	EnterRise   = 12,  -- montée du contenu qui entre
}

local L = ReadingPage.L

export type Page = {
	gui: ScreenGui,
	holder: ScrollingFrame,
	block: Frame,
	show: (instant: boolean?) -> (),
	hide: (instant: boolean?) -> (),
	isShown: () -> boolean,
}

export type Column = {
	Instance: Frame,
	setActive: (index: number) -> (),
}

-- Cette méthode permet de construire le ScreenGui et le bloc de 1280 x 720 d'une page à lire lorsque le client démarre ;
-- la page est masquée tant qu'elle n'est pas montrée.
function ReadingPage.new(name: string, displayOrder: number): Page
	local gui = UIKit.create("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = displayOrder,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local menu = UIKit.menuBlock(gui)
	local holder = menu.Instance
	local shown = false
	local page = { gui = gui, holder = holder, block = menu.block }

	-- Cette méthode permet d'afficher la page (fondu avec 12 px de montée, d'un coup si `instant`) lorsqu'elle s'ouvre.
	function page.show(instant: boolean?)
		shown = true
		gui.Enabled = true
		holder.Interactable = true
		if not instant then
			UIKit.reveal(holder, 0, L.EnterRise)
		end
	end

	-- Cette méthode permet de masquer la page (fondu de sortie, d'un coup si `instant`) lorsqu'elle se ferme.
	function page.hide(instant: boolean?)
		shown = false
		holder.Interactable = false
		if instant or not gui.Enabled then
			gui.Enabled = false
			return
		end
		UIKit.fadeOut(holder, Motion.Exit, function()
			if not shown then
				gui.Enabled = false
			end
		end)
	end

	-- Cette méthode permet de savoir si la page est ouverte lorsqu'un module doit s'y adapter.
	function page.isShown(): boolean
		return shown
	end

	return page :: any
end

-- Cette méthode permet de poser la colonne des catégories (choix de 48 px, actif en aplat os) lorsqu'une page en a ;
-- `onSelect(index)` est appelé au clic, `setActive` marque la catégorie ouverte.
function ReadingPage.column(block: Frame, labels: { string }, onSelect: (index: number) -> ()): Column
	local column = UIKit.frame({
		Name = "Categories",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.ColumnX, L.ColumnY),
		Size = UDim2.fromOffset(L.ColumnWidth, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Parent = block,
	})
	UIKit.create("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, L.ColumnGap),
		Parent = column,
	})
	local choices: { UIKit.Choice } = {}
	for index, label in labels do
		local choice = UIKit.choice(column, label, { Name = "Category" .. index, LayoutOrder = index })
		Locale.apply(choice.Label, label)
		choice.onActivated(function()
			onSelect(index)
		end)
		choices[index] = choice
	end
	return {
		Instance = column,
		setActive = function(active: number)
			for index, choice in choices do
				choice.setActive(index == active)
			end
		end,
	}
end

-- Cette méthode permet de poser un titre de page (Display, capitales, `size` : PageTitle par défaut) lorsqu'une page se
-- construit ; `setTitle` le remplace par un texte français, traduit puis mis en capitales (accents compris).
function ReadingPage.title(
	block: Frame,
	position: UDim2,
	width: number,
	size: number?,
	height: number?
): (TextLabel, (fr: string) -> ())
	local label = UIKit.text({
		Name = "Title",
		Text = "",
		FontFace = F.Display,
		TextSize = size or TS.PageTitle,
		TextColor3 = C.Bone,
		Position = position,
		Size = UDim2.fromOffset(width, height or L.TitleHeight),
		Parent = block,
	})
	-- Cette méthode permet de changer le titre lorsque la catégorie ou l'onglet ouvert change ; il suit la langue.
	local function setTitle(fr: string)
		Locale.bind(label, function()
			return LobbyScreenRules.upper(Locale.t(fr))
		end)
	end
	return label, setTitle
end

-- Cette méthode permet de poser un filet os de 1 px au bas de `parent` lorsqu'une ligne est créée ; sous l'échelle 1
-- (iPad, téléphone), il reste épais d'un px réel (0,8 px se perdait une ligne sur deux).
function ReadingPage.divider(parent: Instance): Frame
	local rule = UIKit.frame({
		Name = "Rule",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = UITheme.Surface.Divider,
		Parent = parent,
	})
	local block = parent:FindFirstAncestor("Block")
	if block then
		-- Cette méthode permet de compenser l'échelle du bloc sur l'épaisseur du filet lorsque la fenêtre change.
		local function fit()
			local scale = block:GetAttribute("Scale")
			-- Offset entier (UDim) : arrondi au-dessus, pour qu'il fasse au moins 1 px réel
			local height = if type(scale) == "number" and scale > 0 and scale < 1 then math.ceil(1 / scale) else 1
			rule.Size = UDim2.new(1, 0, 0, height)
		end
		fit()
		block:GetAttributeChangedSignal("Scale"):Connect(fit)
	end
	return rule
end

-- Cette méthode permet de créer une ligne (nom à gauche en BodySemi 18, filet os de 1 px en bas) lorsqu'une page pose
-- un réglage ou une commande ; `name` est le texte français, traduit ; `width` nil : toute la largeur du parent.
function ReadingPage.row(parent: Instance, name: string, y: number, width: number?, height: number): (Frame, TextLabel)
	local row = UIKit.frame({
		Name = name,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, y),
		Size = if width then UDim2.fromOffset(width, height) else UDim2.new(1, 0, 0, height),
		Parent = parent,
	})
	ReadingPage.divider(row)
	local label = UIKit.text({
		Name = "Name",
		FontFace = F.BodySemi,
		TextSize = TS.Label,
		TextColor3 = C.Bone,
		Size = UDim2.fromScale(0.5, 1),
		Parent = row,
	})
	Locale.apply(label, name)
	return row, label
end

-- Cette méthode permet de poser la rangée des boutons de bas de page (y = 632, 12 px d'écart, de gauche à droite dans
-- l'ordre des LayoutOrder) à partir de `x` lorsqu'une page a des actions ; renvoie la rangée.
function ReadingPage.buttonRow(block: Frame, x: number): Frame
	local row = UIKit.frame({
		Name = "Buttons",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(x, L.ButtonsY),
		Size = UDim2.fromOffset(0, UIKit.KIT.ButtonSize.Y),
		AutomaticSize = Enum.AutomaticSize.X,
		Parent = block,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, L.ButtonGap),
		Parent = row,
	})
	return row
end

return ReadingPage
