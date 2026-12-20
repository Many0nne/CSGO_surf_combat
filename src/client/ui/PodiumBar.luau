-- Barre du haut des menus, charte « Podium » (docs/ui.md, maquettes D-Podium et E-Accueil) : bande d'encre de 96 px
-- sur toute la largeur, zone des boutons Roblox laissée libre à gauche (jusqu'à x ≈ 285), groupe d'onglets centré sur
-- l'écran (choix de l'utilisateur ; la maquette le pose à x 402), onglet ouvert en blanc souligné d'un trait jaune
-- incliné, JOUER en bloc jaune incliné (cerné de blanc quand sa page est ouverte), monnaies à droite. Sous la barre, un
-- message ponctuel (MainMenu.showNotice).
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local PodiumRules = require(script.Parent.PodiumRules)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local PodiumBar = {}

export type Tab = { key: string, text: string }
export type Bar = {
	frame: Frame,
	wallet: Frame,
	setActive: (key: string) -> (),
	dollars: TextLabel,
	dollarIcon: Frame,
	gems: TextLabel?,
	-- Bouton « + » jaune après les gemmes (packs de gemmes, page Shop seulement : F-Shop), absent sans les gemmes
	gemPlus: Frame?,
	setGemPlus: (visible: boolean, action: (() -> ())?) -> (),
	notice: TextLabel,
	noticeBox: Frame,
}

-- Cotes de la maquette (px à 1080p, D-Podium.html)
local NAV_TOP = 15
local NAV_HEIGHT = 66
local NAV_GAP = 6
local TAB_PAD = 21
local TAB_CSS = 24
local UNDERLINE = 6 -- trait jaune incliné sous l'onglet ouvert, à 3 px du bas
local PLAY_KEY = "lobby"
local PLAY_MARGIN = 18
local PLAY_SIZE = Vector2.new(180, NAV_HEIGHT) -- 45 px de part et d'autre du mot
local PLAY_CSS = 33
local PLAY_RING = 4 -- JOUER ouvert : 4 px d'encre puis 4 px de blanc autour du bloc (E-Accueil.html)
local WALLET_RIGHT = 42
local WALLET_GAP = 30
local WALLET_ICON_GAP = 12
local WALLET_CSS = 26
local DOLLAR_ICON = Vector2.new(24, 16)
local GEM_ICON = 16
local PLUS_SIZE = Vector2.new(51, 45) -- « + » des packs de gemmes (F-Shop.html), Oswald 700 30
local PLUS_CSS = 30
local PLUS_GAP = 27 -- écart des monnaies sur la page Shop (F-Shop : 27, les autres maquettes : 30)
local BORDER = 1.5 -- filet bas, blanc à 6 %
local NOTICE_TOP = P.HeaderHeight + 12
local NOTICE_CSS = 20
local NAV_ROBLOX_ZONE = 285 -- zone des boutons Roblox laissée libre (LISEZMOI section 4)
local NAV_GUARD = 30 -- écart minimal entre le groupe d'onglets et la zone Roblox ou le solde

-- Cette méthode permet de poser un onglet en texte (Oswald 500, gris au repos, blanc survolé ou ouvert) lorsque la barre
-- se construit ; renvoie de quoi le marquer ouvert.
local function textTab(nav: Frame, tab: Tab, order: number, onSelect: (string) -> ()): (boolean) -> ()
	local button = UIKit.create("TextButton", {
		Name = "Tab_" .. tab.key,
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(2 * TAB_PAD, NAV_HEIGHT),
		LayoutOrder = order,
		Parent = nav,
	})
	local label = UIKit.podiumText({
		Name = "Label",
		Text = tab.text,
		css = TAB_CSS,
		kind = "display",
		FontFace = PF.DisplayMedium,
		TextColor3 = PC.Text2,
		AutomaticSize = Enum.AutomaticSize.X,
		Position = UDim2.fromOffset(TAB_PAD, 0),
		Size = UDim2.fromScale(0, 1),
		Parent = button,
	})
	local underline = UIKit.slant({
		Name = "Underline",
		Color = PC.Signal,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, TAB_PAD, 1, -3),
		Size = UDim2.fromOffset(0, UNDERLINE),
		Visible = false,
		Parent = button,
	})
	-- Largeur suivie du texte (langue, graisse de l'onglet ouvert) : une taille automatique bouclait avec le trait incliné
	UIKit.fitWidth(button, label, 2 * TAB_PAD, function(width: number)
		underline.Size = UDim2.fromOffset(width, UNDERLINE)
	end)
	local active = false
	button.MouseEnter:Connect(function()
		label.TextColor3 = PC.Text
	end)
	button.MouseLeave:Connect(function()
		label.TextColor3 = if active then PC.Text else PC.Text2
	end)
	button.Activated:Connect(function()
		onSelect(tab.key)
	end)
	return function(isActive: boolean)
		active = isActive
		underline.Visible = isActive
		label.FontFace = if isActive then PF.DisplaySemi else PF.DisplayMedium
		label.TextColor3 = if isActive then PC.Text else PC.Text2
	end
end

-- Cette méthode permet de poser JOUER, bloc jaune incliné à texte d'encre (Oswald 700 33), lorsque la barre se
-- construit ; renvoie de quoi le cerner (encre puis blanc) quand sa page est ouverte.
local function playTab(nav: Frame, tab: Tab, order: number, onSelect: (string) -> ()): (boolean) -> ()
	local box = UIKit.frame({
		Name = "Tab_" .. tab.key,
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(PLAY_SIZE.X + 2 * PLAY_MARGIN, NAV_HEIGHT),
		LayoutOrder = order,
		Parent = nav,
	})
	local center = UDim2.fromScale(0.5, 0.5)
	local anchor = Vector2.new(0.5, 0.5)
	local ring = UIKit.slant({
		Name = "Ring",
		Color = PC.Text,
		AnchorPoint = anchor,
		Position = center,
		Size = UDim2.fromOffset(PLAY_SIZE.X + 4 * PLAY_RING, PLAY_SIZE.Y + 4 * PLAY_RING),
		Visible = false,
		Parent = box,
	})
	UIKit.slant({
		Name = "RingGap",
		Color = PC.Ink,
		AnchorPoint = anchor,
		Position = center,
		Size = UDim2.fromOffset(PLAY_SIZE.X + 2 * PLAY_RING, PLAY_SIZE.Y + 2 * PLAY_RING),
		Parent = ring,
	})
	local block, fill = UIKit.slant({
		Name = "Block",
		Color = PC.Signal,
		AnchorPoint = anchor,
		Position = center,
		Size = UDim2.fromOffset(PLAY_SIZE.X, PLAY_SIZE.Y),
		Parent = box,
	})
	UIKit.podiumText({
		Name = "Label",
		Text = tab.text,
		css = PLAY_CSS,
		kind = "display",
		TextColor3 = PC.Ink,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = block,
	})
	local button = UIKit.create("TextButton", {
		Name = "Hit",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = block,
	})
	button.MouseEnter:Connect(function()
		fill.BackgroundColor3 = PC.SignalHover
	end)
	button.MouseLeave:Connect(function()
		fill.BackgroundColor3 = PC.Signal
	end)
	button.Activated:Connect(function()
		onSelect(tab.key)
	end)
	return function(isActive: boolean)
		ring.Visible = isActive
	end
end

-- Cette méthode permet de poser une monnaie (icône puis montant en Roboto Condensed 700) dans la rangée de droite
-- lorsque la barre se construit ; renvoie le montant et l'icône.
local function wallet(row: Frame, name: string, order: number, gem: boolean): (TextLabel, Frame)
	local item = UIKit.frame({
		Name = name,
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, NAV_HEIGHT),
		LayoutOrder = order,
		Parent = row,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, WALLET_ICON_GAP),
		Parent = item,
	})
	local diagonal = GEM_ICON * math.sqrt(2)
	local icon = UIKit.frame({
		Name = "Icon",
		BackgroundTransparency = 1,
		Size = if gem then UDim2.fromOffset(diagonal, diagonal) else UDim2.fromOffset(DOLLAR_ICON.X, DOLLAR_ICON.Y),
		LayoutOrder = 1,
		Parent = item,
	})
	UIKit.frame({
		Name = "Shape",
		BackgroundColor3 = if gem then PC.Gems else PC.Dollars,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = if gem then UDim2.fromOffset(GEM_ICON, GEM_ICON) else UDim2.fromScale(1, 1),
		Rotation = if gem then 45 else 0,
		Parent = icon,
	})
	local amount = UIKit.podiumText({
		Name = "Amount",
		Text = "",
		css = WALLET_CSS,
		FontFace = PF.BodyBold,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		LayoutOrder = 2,
		Parent = item,
	})
	return amount, icon
end

-- Cette méthode permet de poser le « + » jaune incliné des packs de gemmes après les gemmes lorsque la barre se
-- construit avec les gemmes ; masqué jusqu'à ce que la page Shop le montre. Renvoie le bouton et de quoi le régler.
local function gemPlus(row: Frame, layout: UIListLayout): (Frame, (boolean, (() -> ())?) -> ())
	local box, fill = UIKit.slant({
		Name = "GemPlus",
		Color = PC.Signal,
		Size = UDim2.fromOffset(PLUS_SIZE.X, PLUS_SIZE.Y),
		LayoutOrder = 3,
		Visible = false,
		Parent = row,
	})
	UIKit.podiumText({
		Name = "Label",
		Text = "+",
		css = PLUS_CSS,
		kind = "display",
		TextColor3 = PC.Ink,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = box,
	})
	local hit = UIKit.create("TextButton", {
		Name = "Hit",
		Text = "",
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = box,
	})
	local action: (() -> ())? = nil
	hit.MouseEnter:Connect(function()
		fill.BackgroundColor3 = PC.SignalHover
	end)
	hit.MouseLeave:Connect(function()
		fill.BackgroundColor3 = PC.Signal
	end)
	hit.Activated:Connect(function()
		if action then
			action()
		end
	end)
	return box,
		function(visible: boolean, onClick: (() -> ())?)
			action = onClick
			box.Visible = visible
			layout.Padding = UDim.new(0, if visible then PLUS_GAP else WALLET_GAP)
			if not visible then
				fill.BackgroundColor3 = PC.Signal
			end
		end
end

-- Cette méthode permet de construire la barre du haut dans une racine Podium lorsque le menu s'initialise : `tabs` dans
-- l'ordre d'affichage (clé « lobby » = JOUER), `onSelect(clé)` au clic, `withGems` pour afficher les gemmes.
function PodiumBar.build(root: Frame, tabs: { Tab }, onSelect: (string) -> (), withGems: boolean): Bar
	local bar = UIKit.frame({
		Name = "PodiumBar",
		BackgroundColor3 = PC.Ink,
		Size = UDim2.new(1, 0, 0, P.HeaderHeight),
		ZIndex = 5,
		Parent = root,
	})
	UIKit.frame({
		Name = "Border",
		BackgroundColor3 = PC.Text,
		BackgroundTransparency = 0.94,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, BORDER),
		Parent = bar,
	})
	local nav = UIKit.frame({
		Name = "Nav",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(P.NavLeft, NAV_TOP),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, NAV_HEIGHT),
		Parent = bar,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, NAV_GAP),
		Parent = nav,
	})
	local markers: { [string]: (boolean) -> () } = {}
	for i, tab in tabs do
		markers[tab.key] = if tab.key == PLAY_KEY
			then playTab(nav, tab, i, onSelect)
			else textTab(nav, tab, i, onSelect)
	end
	local row = UIKit.frame({
		Name = "Wallet",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -WALLET_RIGHT, 0, NAV_TOP),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, NAV_HEIGHT),
		Parent = bar,
	})
	local rowLayout = UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, WALLET_GAP),
		Parent = row,
	})
	local dollars, dollarIcon = wallet(row, "Dollars", 1, false)
	local gems = if withGems then (wallet(row, "Gems", 2, true)) else nil
	local plus: Frame?, setPlus: ((boolean, (() -> ())?) -> ())? = nil, nil
	if withGems then
		plus, setPlus = gemPlus(row, rowLayout)
	end
	-- Groupe d'onglets centré sur l'écran (choix de l'utilisateur : la maquette le pose à x 402), décalé du minimum
	-- pour laisser libres les boutons Roblox et ne pas toucher le solde
	local function placeNav()
		local s = root:GetAttribute("Scale")
		local scale = if type(s) == "number" and s > 0 then s else 1
		local barWidth = bar.AbsoluteSize.X / scale
		local navWidth = nav.AbsoluteSize.X / scale
		-- Boutons Roblox : leur bord droit en px réels (TopbarInset), jamais moins que la zone de la maquette
		local robloxRight = math.max(NAV_ROBLOX_ZONE, GuiService.TopbarInset.Min.X / scale)
		-- Solde masqué : il ne limite plus la barre (sa position serait celle d'un cadre invisible)
		local walletLeft = if row.Visible
			then (row.AbsolutePosition.X - bar.AbsolutePosition.X) / scale
			else barWidth + NAV_GUARD
		local left = PodiumRules.navLeft(barWidth, navWidth, robloxRight + NAV_GUARD, walletLeft - NAV_GUARD)
		nav.Position = UDim2.fromOffset(left, NAV_TOP)
	end
	nav:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeNav)
	row:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeNav)
	row:GetPropertyChangedSignal("Visible"):Connect(placeNav)
	bar:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeNav)
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(placeNav)
	task.defer(placeNav)
	-- Message ponctuel sous la barre, centré, sur une pastille d'encre
	local noticeBox = UIKit.frame({
		Name = "Notice",
		BackgroundColor3 = PC.Ink,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, NOTICE_TOP),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		Visible = false,
		ZIndex = 5,
		Parent = root,
	})
	UIKit.padding(noticeBox, 8, 18, 8, 18)
	local notice = UIKit.podiumText({
		Name = "Text",
		Text = "",
		css = NOTICE_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Danger,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		Parent = noticeBox,
	})
	return {
		frame = bar,
		wallet = row,
		-- Cette méthode permet de marquer l'onglet de la page ouverte (souligné, ou JOUER cerné) lorsque la page change.
		setActive = function(key: string)
			for tabKey, mark in markers do
				mark(tabKey == key)
			end
		end,
		dollars = dollars,
		dollarIcon = dollarIcon,
		gems = gems,
		gemPlus = plus,
		-- Cette méthode permet de montrer ou masquer le « + » des packs de gemmes (et son action) lorsque la page Shop
		-- s'ouvre, se ferme ou que les packs deviennent disponibles ; sans effet sans les gemmes.
		setGemPlus = function(visible: boolean, action: (() -> ())?)
			if setPlus then
				setPlus(visible, action)
			end
		end,
		notice = notice,
		noticeBox = noticeBox,
	}
end

-- Cette méthode permet d'écrire un message traduit sous la barre lorsque l'orchestrateur doit expliquer un retour au
-- menu imprévu (gabarit français `text` + `args`).
function PodiumBar.setNotice(bar: Bar, text: string?, args: { [string]: any }?)
	bar.noticeBox.Visible = text ~= nil
	if text then
		Locale.apply(bar.notice, text, args)
	end
end

return PodiumBar
