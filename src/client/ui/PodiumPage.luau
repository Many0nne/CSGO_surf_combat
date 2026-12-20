-- Gabarit des pages secondaires du menu en charte « Podium » (Réglages, Infos, Apprendre, Feedback ; docs/ui.md) : un
-- ScreenGui sous la barre du menu, racine à l'échelle 1920 x 1080, fond d'encre opaque, grand bloc incliné à la couleur
-- de la page avec son mot géant, colonne à gauche (x 48, y 126, 720 px) qui commence par le titre et son sous-titre.
-- Briques communes : ligne de liste (catégorie, rubrique), boutons inclinés (principal jaune, fantôme), panneau opaque à
-- coin coupé posé sur le bloc, touche (keycap).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local PodiumRules = require(script.Parent.PodiumRules)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local PodiumPage = {}

-- Cotes de la maquette (px à 1080p, H-Reglages / I-Infos / J-Apprendre / K-Feedback)
PodiumPage.ColumnWidth = 720
PodiumPage.ColumnBottom = 24 -- la colonne finit à 24 px du bas (126 + 930 = 1056)
local TITLE_CSS = 51
local TITLE_CENTER = 26 -- centre des capitales du titre (interligne 1)
local SUB_CSS = 21
local SUB_GAP = 18
local SUB_CENTER = 38 -- même ligne de base que le titre
PodiumPage.ListTop = 75 -- titre (51) + 24
local ROW_MARK = 8
local ROW_NAME_X = 29 -- filet (8) + 21
local ROW_SUB_CSS = 18
local ROW_PAD_RIGHT = 27
local ROW_HOVER = Color3.fromRGB(34, 37, 46) -- #22252E (décision de l'utilisateur : survol bien visible)
local GHOST_HOVER = 0.92 -- fond blanc à 8 % au survol d'un bouton fantôme
local PANEL_OPACITY = 0.92 -- encre à 92 % de la maquette, rendue opaque (PodiumRules.panelColor)
local KEY_SHADOW = 4
local KEY_SHADOW_TRANSPARENCY = 0.55

-- Surface Podium : un ScreenGui et sa racine à l'échelle 1920 x 1080 (page du menu ou surcouche en partie)
export type Surface = {
	gui: ScreenGui,
	root: Frame,
	-- Cette méthode permet d'oublier un survol à la fermeture (un bouton quitté pendant que la page est masquée
	-- resterait allumé).
	onHide: (reset: () -> ()) -> (),
	show: () -> (),
	hide: () -> (),
}

export type Page = {
	gui: ScreenGui,
	root: Frame,
	column: Frame,
	slabColor: Color3,
	-- Grand bloc de la page (couleur et mot changeables : Shop selon la monnaie de la caisse choisie)
	slab: UIKit.PodiumSlab,
	onHide: (reset: () -> ()) -> (),
	show: () -> (),
	hide: () -> (),
}

export type ListRow = {
	frame: Frame,
	name: TextLabel,
	sub: TextLabel,
	hit: TextButton,
	-- Cette méthode permet de marquer la ligne comme ouverte (fond jaune, filet d'encre) ou non lorsque la rubrique change.
	setActive: (active: boolean) -> (),
}

export type Button = {
	frame: Frame,
	hit: TextButton,
	label: TextLabel,
	-- Cette méthode permet d'activer ou d'atténuer le bouton lorsque son action devient possible ou non.
	setEnabled: (enabled: boolean) -> (),
}

-- Cette méthode permet de poser un bouton invisible sur toute la surface d'un élément lorsqu'il doit répondre au clic
-- et au survol (les éléments inclinés ne sont pas eux-mêmes des boutons).
function PodiumPage.hitButton(parent: GuiObject, zIndex: number?): TextButton
	return UIKit.create("TextButton", {
		Name = "Hit",
		Text = "",
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1),
		ZIndex = zIndex or 5,
		Parent = parent,
	})
end

-- Cette méthode permet de poser un bouton fantôme incliné (fond transparent, contour blanc, fond blanc à 8 % au survol)
-- lorsqu'une flèche ‹ › ou un bouton secondaire est construit ; renvoie le cadre, son bouton et de quoi oublier le survol.
function PodiumPage.ghost(
	props: { [string]: any },
	stroke: number,
	strokeTransparency: number
): (Frame, TextButton, () -> ())
	props.Color = PC.Text
	props.Transparency = 1
	props.Stroke = { Color = PC.Text, Thickness = stroke, Transparency = strokeTransparency }
	local box, fill = UIKit.slant(props)
	local hit = PodiumPage.hitButton(box)
	hit.MouseEnter:Connect(function()
		fill.BackgroundTransparency = GHOST_HOVER
	end)
	hit.MouseLeave:Connect(function()
		fill.BackgroundTransparency = 1
	end)
	return box, hit, function()
		fill.BackgroundTransparency = 1
	end
end

-- Cette méthode permet de poser un bouton incliné à libellé Oswald lorsqu'une page a une action : « primary » (jaune,
-- texte d'encre, survol plus clair) ou « ghost » (contour blanc à 40 %) ; `width` fixe sa largeur, sinon le libellé et
-- `pad` de chaque côté. Atténué (`setEnabled(false)`), il ne répond plus.
function PodiumPage.button(
	page: Surface,
	parent: GuiObject,
	kind: "primary" | "ghost",
	text: string,
	props: {
		css: number,
		height: number,
		width: number?,
		pad: number?,
		position: UDim2?,
		anchor: Vector2?,
	}
): Button
	local enabled = true
	local slantProps = {
		Name = text,
		AnchorPoint = props.anchor,
		Position = props.position,
		Size = UDim2.fromOffset(props.width or 2 * (props.pad or 42), props.height),
		Parent = parent,
	}
	local box: Frame, hit: TextButton, fill: Frame?
	if kind == "primary" then
		slantProps.Color = PC.Signal
		box, fill = UIKit.slant(slantProps)
		hit = PodiumPage.hitButton(box)
	else
		local reset
		box, hit, reset = PodiumPage.ghost(slantProps, 3, 0.6)
		page.onHide(reset)
	end
	local label = UIKit.podiumText({
		Name = "Label",
		Text = text,
		css = props.css,
		kind = "display",
		TextColor3 = if kind == "primary" then PC.Ink else PC.Text,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, props.height),
		ZIndex = 2,
		Parent = box,
	})
	if not props.width then
		UIKit.fitWidth(box, label, 2 * (props.pad or 42))
	end
	-- Cette méthode permet de peindre le bouton principal selon son état (actif, survolé, atténué).
	local function paint(hovered: boolean)
		if fill then
			fill.BackgroundColor3 = if not enabled then PC.Card2 elseif hovered then PC.SignalHover else PC.Signal
		end
		label.TextColor3 = if not enabled then PC.Text3 elseif kind == "primary" then PC.Ink else PC.Text
	end
	if fill then
		hit.MouseEnter:Connect(function()
			paint(true)
		end)
		hit.MouseLeave:Connect(function()
			paint(false)
		end)
		page.onHide(function()
			paint(false)
		end)
	end
	return {
		frame = box,
		hit = hit,
		label = label,
		setEnabled = function(value: boolean)
			enabled = value
			hit.Active = value
			hit.AutoButtonColor = false
			paint(false)
		end,
	}
end

-- Cette méthode permet de poser une ligne de liste de la colonne (catégorie des Réglages, rubrique d'Infos) lorsque la
-- page se construit : fond `Card`, nom Oswald 600, texte d'appoint à droite ; ouverte : fond jaune, texte d'encre et
-- filet d'encre de 8 px à gauche ; survolée : `#22252E` (ou jaune clair si elle est ouverte).
function PodiumPage.listRow(
	page: Page,
	props: { name: string, top: number, height: number, css: number, parent: GuiObject? }
): ListRow
	local active = false
	local box = UIKit.frame({
		Name = props.name,
		BackgroundColor3 = PC.Card,
		Position = UDim2.fromOffset(0, props.top),
		Size = UDim2.fromOffset(PodiumPage.ColumnWidth, props.height),
		Parent = props.parent or page.column,
	})
	local mark = UIKit.frame({
		Name = "Mark",
		BackgroundColor3 = PC.Ink,
		BackgroundTransparency = 1,
		Size = UDim2.new(0, ROW_MARK, 1, 0),
		Parent = box,
	})
	local name = UIKit.podiumText({
		Name = "Name",
		Text = props.name,
		css = props.css,
		kind = "display",
		FontFace = PF.DisplaySemi,
		Position = UDim2.fromOffset(ROW_NAME_X, 0),
		Size = UDim2.new(1, -ROW_NAME_X, 1, 0),
		Parent = box,
	})
	local sub = UIKit.podiumText({
		Name = "Sub",
		Text = "",
		css = ROW_SUB_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Text3,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -ROW_PAD_RIGHT, 0, 0),
		Size = UDim2.new(0, 240, 1, 0),
		Parent = box,
	})
	-- Cette méthode permet de peindre la ligne selon son état (ouverte, survolée) lorsqu'il change.
	local function paint(hovered: boolean)
		box.BackgroundColor3 = if active
			then (if hovered then PC.SignalHover else PC.Signal)
			else (if hovered then ROW_HOVER else PC.Card)
		mark.BackgroundTransparency = if active then 0 else 1
		name.TextColor3 = if active then PC.Ink else PC.Text
		sub.TextColor3 = if active then PC.Ink else PC.Text3
	end
	local hit = PodiumPage.hitButton(box)
	hit.MouseEnter:Connect(function()
		paint(true)
	end)
	hit.MouseLeave:Connect(function()
		paint(false)
	end)
	page.onHide(function()
		paint(false)
	end)
	return {
		frame = box,
		name = name,
		sub = sub,
		hit = hit,
		setActive = function(value: boolean)
			active = value
			paint(false)
		end,
	}
end

-- Cette méthode permet de poser le panneau opaque posé sur le grand bloc (coin haut droit coupé de `cut` px) lorsqu'une
-- page affiche son contenu à droite ; sa couleur est celle de l'encre à 92 % sur le bloc de la maquette.
function PodiumPage.panel(page: Page, props: { [string]: any }, cut: number): Frame
	props.Name = props.Name or "Panel"
	props.BackgroundColor3 = PodiumRules.panelColor(page.slabColor, PC.Ink, PANEL_OPACITY)
	props.ZIndex = props.ZIndex or 2
	props.Parent = page.root
	local panel = UIKit.frame(props)
	UIKit.cutCorner(panel, cut, page.slabColor)
	return panel
end

-- Cette méthode permet de poser une touche (keycap claire `#E6E8EC` à texte d'encre Oswald, ombre de 4 px dessous)
-- lorsqu'une page cite une touche ; elle s'élargit avec son texte (`pad` de chaque côté, `min` px au moins). `className`
-- « TextButton » pour une touche cliquable. Renvoie le cadre (largeur calée sur la touche) et la touche.
function PodiumPage.keycap(
	parent: GuiObject,
	props: {
		css: number,
		height: number,
		pad: number,
		min: number,
		className: string?,
		layoutOrder: number?,
	}
): (Frame, TextLabel)
	local holder = UIKit.frame({
		Name = "Cap",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(props.min, props.height),
		LayoutOrder = props.layoutOrder or 0,
		Parent = parent,
	})
	local shadow = UIKit.frame({
		Name = "Shadow",
		BackgroundColor3 = PC.Ink,
		BackgroundTransparency = KEY_SHADOW_TRANSPARENCY,
		Position = UDim2.fromOffset(0, props.height),
		Size = UDim2.fromOffset(props.min, KEY_SHADOW),
		Parent = holder,
	})
	local cap = UIKit.podiumText({
		className = props.className,
		Name = "Face",
		Text = "",
		css = props.css,
		kind = "display",
		TextColor3 = PC.Ink,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundTransparency = 0,
		BackgroundColor3 = PC.Keycap,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, props.height),
		ZIndex = 2,
		Parent = holder,
	})
	UIKit.padding(cap, 0, props.pad, 0, props.pad)
	-- Piège (mesuré dans Studio) : la taille automatique ajoute la marge intérieure après le minimum, qui porte donc
	-- sur le texte seul
	UIKit.create("UISizeConstraint", {
		MinSize = Vector2.new(math.max(props.min - 2 * props.pad, 0), props.height),
		Parent = cap,
	})
	UIKit.fitWidth(holder, cap, 0, function(width: number)
		shadow.Size = UDim2.fromOffset(width, KEY_SHADOW)
	end)
	return holder, cap
end

-- Cette méthode permet de construire une page Podium (son ScreenGui DisplayOrder 2, sous la barre du menu ; fond
-- d'encre, grand bloc à `slabColor` avec le mot géant `word` traduit, colonne à gauche avec `title` et `subtitle`)
-- lorsque son écran s'initialise.
function PodiumPage.new(name: string, slabColor: Color3, word: string, title: string, subtitle: string): Page
	local gui = UIKit.create("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 2,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local root = UIKit.podiumRoot(gui)
	UIKit.frame({ Name = "Ink", BackgroundColor3 = PC.Ink, Size = UDim2.fromScale(1, 1), ZIndex = 0, Parent = root })
	local slab = UIKit.podiumSlab(root, slabColor)
	slab.setWord(Locale.t(word))
	Locale.onChanged(function()
		slab.setWord(Locale.t(word))
	end)

	local column = UIKit.frame({
		Name = "Column",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(P.Edge, P.ColumnTop),
		Size = UDim2.new(0, PodiumPage.ColumnWidth, 1, -(P.ColumnTop + PodiumPage.ColumnBottom)),
		ZIndex = 3,
		Parent = root,
	})
	local titleLabel = UIKit.podiumText({
		Name = "Title",
		Text = title,
		css = TITLE_CSS,
		kind = "display",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(0, TITLE_CENTER),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, PodiumRules.lineHeight(TITLE_CSS, "display")),
		Parent = column,
	})
	local sub = UIKit.podiumText({
		Name = "Subtitle",
		Text = subtitle,
		css = SUB_CSS,
		TextColor3 = PC.Text2,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(0, SUB_CENTER),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, PodiumRules.lineHeight(SUB_CSS, "body")),
		Parent = column,
	})
	UIKit.fitWidth(
		UIKit.frame({ Name = "TitleWidth", BackgroundTransparency = 1, Parent = column }),
		titleLabel,
		0,
		function(width: number)
			sub.Position = UDim2.fromOffset(width + SUB_GAP, SUB_CENTER)
		end
	)

	local resets: { () -> () } = {}
	local page = { gui = gui, root = root, column = column, slabColor = slabColor, slab = slab }
	function page.onHide(reset: () -> ())
		table.insert(resets, reset)
	end
	-- Cette méthode permet d'afficher la page lorsqu'elle s'ouvre.
	function page.show()
		gui.Enabled = true
	end
	-- Cette méthode permet de masquer la page et d'éteindre ses survols lorsqu'elle se ferme.
	function page.hide()
		gui.Enabled = false
		for _, reset in resets do
			reset()
		end
	end
	return page :: any
end

-- Cette méthode permet de construire une surcouche Podium en partie (menu en partie, ses Réglages : un ScreenGui
-- `displayOrder` au-dessus du voile, racine à l'échelle, sans fond ni bloc, le jeu reste visible autour) lorsque son
-- écran s'initialise.
function PodiumPage.overlay(name: string, displayOrder: number): Surface
	local gui = UIKit.create("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = displayOrder,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local resets: { () -> () } = {}
	local surface = { gui = gui, root = UIKit.podiumRoot(gui) }
	function surface.onHide(reset: () -> ())
		table.insert(resets, reset)
	end
	-- Cette méthode permet d'afficher la surcouche lorsqu'elle s'ouvre.
	function surface.show()
		gui.Enabled = true
	end
	-- Cette méthode permet de masquer la surcouche et d'éteindre ses survols lorsqu'elle se ferme.
	function surface.hide()
		gui.Enabled = false
		for _, reset in resets do
			reset()
		end
	end
	return surface :: any
end

return PodiumPage
