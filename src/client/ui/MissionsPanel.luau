-- Missions du jour à l'écran (#731, docs/ui.md « Missions du jour »), charte « Podium » : tuiles du lobby avec RÉCUPÉRER
-- (`tiles`), liste à côté du classement de Tab (`board`) et rangée sous le niveau à la fin du round (`result`). Jamais
-- sur le HUD. Lit l'attribut informatif `Missions` du Player (MissionRules.view) et l'heure du serveur ; la récompense
-- est demandée au serveur (remote `ClaimMission`), qui décide de tout. Un panneau ne se redessine que s'il est affiché
-- (`setActive`) : l'attribut change à chaque kill.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EconomyRules = require(Shared:WaitForChild("EconomyRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local MissionRules = require(Shared:WaitForChild("MissionRules"))
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local LocalLevel = require(script.Parent.Parent.systems.inventory.LocalLevel)
local CrateArt = require(script.Parent.CrateArt)
local PodiumRules = require(script.Parent.PodiumRules)
local Rules = require(script.Parent.MissionPanelRules)
local UIKit = require(script.Parent.UIKit)

local PC = UITheme.Podium.Colors
local PF = UITheme.Podium.Fonts

local MissionsPanel = {}

local REFRESH_PERIOD = 20 -- s entre deux repeintes du temps restant (minutes affichées) et du passage de minuit UTC
local BAR_HEIGHT = 5
local BAR_EMPTY = 0.85 -- fond de la barre : blanc à 15 %, comme la jauge de niveau
-- Tuiles du lobby
local TILE_PAD = 15
local TILE_NAME_CSS = 20
local TILE_INFO_CSS = 18
local CLAIM_CSS = 24
local MONEY_SCALE = 0.72 -- liasse de 36 px ramenée à 26 px à côté des petits textes
local CRATE_WIDTH = 96
local CRATE_RATIO = 1.1 -- largeur / hauteur du rendu de la caisse dans sa case
-- Liste de Tab
local BOARD_HEAD = 48 -- même hauteur que la barre jaune des colonnes, à côté
local BOARD_ROW = 51
local BOARD_NAME_CSS = 20
local BOARD_TILE_TOP = 15
local BOARD_TILE_HEIGHT = 84
local BOARD_INK = 0.1
-- Rangée de fin de round
local RESULT_GAP = 18
type ResultLayout = { head: number, headCss: number, remindCss: number, row: number, nameCss: number }
local RESULT_LAYOUT: ResultLayout = { head = 30, headCss = 18, remindCss = 16, row = 34, nameCss = 18 }
-- Téléphone : deux missions seulement, textes à la taille de ceux du tableau
local RESULT_SMALL: ResultLayout = { head = 36, headCss = 25, remindCss = 23, row = 42, nameCss = 25 }

-- Messages d'un refus (gabarits français, traduits par Locale)
local REFUSALS: { [string]: string } = {
	claimed = "DÉJÀ RÉCUPÉRÉE",
	loading = "SOLDE EN CHARGEMENT",
}
local REFUSAL_DEFAULT = "RÉESSAIE PLUS TARD"
local CRATE_NOTICE = "CAISSE BASIQUE GAGNÉE, À OUVRIR AU SHOP"

-- Solde de la barre du menu pendant une récompense : figé à la demande, rendu à l'arrivée des billets (MainMenu)
export type Wallet = {
	hold: () -> (),
	release: (animate: boolean) -> (),
	celebrate: (from: GuiObject) -> (),
}
export type Tiles = {
	frame: Frame,
	setActive: (active: boolean) -> (),
	countdown: () -> (string?, { [string]: any }?), -- temps avant les missions suivantes (nil : pas chargées)
}
export type List = { frame: Frame, setActive: (active: boolean) -> () }

-- Cette méthode permet de lire les missions à afficher ; nil tant que le serveur ne les a pas publiées.
local function current(): MissionRules.View?
	return MissionRules.view(Players.LocalPlayer:GetAttribute(MissionRules.ATTRIBUTE), workspace:GetServerTimeNow())
end

-- Cette méthode permet de lire l'échelle de la racine Podium d'un panneau lorsqu'il se dessine.
local function scaleOf(frame: GuiObject): number
	local root = frame:FindFirstAncestor("PodiumRoot")
	local scale = root and root:GetAttribute("Scale")
	return if type(scale) == "number" and scale > 0 then scale else 1
end

-- Cette méthode permet de suivre ce qui change un panneau affiché (attribut, échelle de l'écran, temps) ; rend de quoi
-- l'activer : `paint` n'est appelé que lorsqu'il est affiché, et une fois à l'activation.
local function follow(frame: Frame, paint: () -> ()): (boolean) -> ()
	local active = false
	-- Cette méthode permet de redessiner le panneau lorsque ce qu'il montre change et qu'il est affiché.
	local function refresh()
		if active then
			paint()
		end
	end
	Players.LocalPlayer:GetAttributeChangedSignal(MissionRules.ATTRIBUTE):Connect(refresh)
	local root = frame:FindFirstAncestor("PodiumRoot")
	if root then
		root:GetAttributeChangedSignal("Scale"):Connect(refresh)
	end
	task.spawn(function()
		while frame:IsDescendantOf(game) do
			task.wait(REFRESH_PERIOD)
			refresh()
		end
	end)
	return function(value: boolean)
		active = value
		refresh()
	end
end

-- Cette méthode permet de vider un cadre lorsqu'il se redessine.
local function clear(frame: Frame)
	for _, child in frame:GetChildren() do
		child:Destroy()
	end
end

-- Cette méthode permet de poser le nom d'une mission (objectif compris, traduit) lorsqu'une tuile ou une ligne se dessine.
local function nameText(mission: MissionRules.Mission, props: { [string]: any }): TextLabel
	props.Name = "Name"
	props.Text = ""
	props.FontFace = PF.BodyBold
	props.TextTruncate = Enum.TextTruncate.AtEnd
	local label = UIKit.podiumText(props)
	Locale.apply(label, mission.text, MissionRules.textArgs(mission))
	return label
end

-- Cette méthode permet de poser la barre d'avancée d'une mission : blanche en cours, jaune une fois finie.
local function progressBar(parent: GuiObject, entry: MissionRules.Entry, position: UDim2, size: UDim2)
	local back = UIKit.frame({
		Name = "Bar",
		BackgroundColor3 = PC.Text,
		BackgroundTransparency = BAR_EMPTY,
		Position = position,
		Size = size,
		ZIndex = 3,
		Parent = parent,
	})
	UIKit.frame({
		Name = "Fill",
		BackgroundColor3 = if entry.state == "open" then PC.Text else PC.Signal,
		Size = UDim2.fromScale(math.clamp(entry.count / entry.mission.target, 0, 1), 1),
		ZIndex = 4,
		Parent = back,
	})
end

-- Cette méthode permet de poser les gains d'une mission (dollars, liasse, XP) sur une ligne lorsqu'une tuile se dessine.
local function gains(
	parent: GuiObject,
	mission: MissionRules.Mission,
	color: Color3,
	align: Enum.HorizontalAlignment,
	props: { [string]: any }
)
	local row = UIKit.frame({
		Name = "Gains",
		BackgroundTransparency = 1,
		Position = props.Position,
		Size = props.Size,
		ZIndex = 4,
		Parent = parent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = align,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 6),
		Parent = row,
	})
	-- Cette méthode permet de poser un des textes de la ligne à sa place.
	local function part(order: number): TextLabel
		return UIKit.podiumText({
			Name = "Part" .. order,
			Text = "",
			css = TILE_INFO_CSS,
			FontFace = PF.BodyBold,
			TextColor3 = color,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromScale(0, 1),
			LayoutOrder = order,
			ZIndex = 4,
			Parent = row,
		})
	end
	part(1).Text = WalletRules.format(mission.dollars)
	local icon = UIKit.podiumCurrency(row, WalletRules.DOLLARS, { Name = "Icon", LayoutOrder = 2, ZIndex = 4 })
	UIKit.create("UIScale", { Scale = MONEY_SCALE, Parent = icon })
	if mission.xp > 0 then
		Locale.apply(part(3), "+{n} XP", { n = mission.xp })
	end
end

-- Cette méthode permet de poser la case « Finir les trois » (caisse rendue à droite) dans un cadre lorsqu'un panneau se
-- construit ; rend de quoi l'écrire selon l'état des trois missions.
local function bonusCase(frame: Frame): (boolean) -> ()
	local title = UIKit.podiumText({
		Name = "Name",
		Text = "",
		css = TILE_NAME_CSS,
		FontFace = PF.BodyBold,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(TILE_PAD, 0),
		Size = UDim2.new(1, -(TILE_PAD + CRATE_WIDTH), 0.5, 0),
		ZIndex = 3,
		Parent = frame,
	})
	Locale.apply(title, "Finir les trois")
	local reward = UIKit.podiumText({
		Name = "Reward",
		Text = "",
		css = TILE_INFO_CSS,
		FontFace = PF.BodyBold,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.new(0, TILE_PAD, 0.5, 0),
		Size = UDim2.new(1, -(TILE_PAD + CRATE_WIDTH), 0.5, -BAR_HEIGHT),
		ZIndex = 3,
		Parent = frame,
	})
	local art = UIKit.frame({
		Name = "Art",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -9, 0.5, 0),
		Size = UDim2.new(0, CRATE_WIDTH - 12, 1, -6),
		ZIndex = 3,
		Parent = frame,
	})
	UIKit.create("UIAspectRatioConstraint", { AspectRatio = CRATE_RATIO, Parent = art })
	local drawn = false
	return function(complete: boolean)
		-- Caisse gagnée puis déjà ouverte au shop : plus rien à y faire
		local toOpen = complete and LocalLevel.crates("basic") > 0
		local text = if toOpen then "À ouvrir au shop" elseif complete then "Récupéré ✓" else "+1 caisse basique"
		Locale.apply(reward, text)
		reward.TextColor3 = if toOpen then PC.Signal elseif complete then PC.Text3 else PC.Text2
		-- Caisse rendue à la première apparition : son modèle n'est pas cloné au démarrage du jeu
		if not drawn then
			drawn = true
			for index, crate in ShopCatalog.CRATES do
				if crate.range == "basic" then
					CrateArt.draw(art, index, CRATE_RATIO)
					break
				end
			end
		end
	end
end

-- ── Lobby ──────────────────────────────────────────────────────────────────

-- Cette méthode permet de construire les quatre tuiles du lobby (deux par rangée, `width` px au total) : avancée et gains,
-- RÉCUPÉRER sur une mission finie, « Finir les trois ». `onResize` suit leur hauteur (0 : rien à montrer) ; `notice`
-- affiche un message sous la barre du menu.
function MissionsPanel.tiles(
	parent: GuiObject,
	width: number,
	wallet: Wallet,
	notice: (text: string, args: { [string]: any }?, good: boolean?) -> (),
	onResize: (height: number) -> ()
): Tiles
	local frame = UIKit.frame({
		Name = "MissionTiles",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(width, 0),
		Visible = false,
		Parent = parent,
	})
	local list = UIKit.frame({
		Name = "List",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Parent = frame,
	})
	local tileWidth = (width - Rules.TILE_GAP) / 2
	local bonus = UIKit.frame({
		Name = "Bonus",
		BackgroundColor3 = PC.Card,
		Visible = EconomyRules.SHOP_ENABLED,
		Parent = frame,
	})
	local paintBonus = bonusCase(bonus)
	local claiming: string? = nil
	local drawnKey: string? = nil
	local paint: () -> ()

	-- Cette méthode permet de demander la récompense d'une mission lorsque le joueur clique RÉCUPÉRER : solde figé jusqu'à
	-- l'arrivée des billets (l'attribut `Dollars` arrive avant la réponse).
	local function claim(mission: MissionRules.Mission, tile: Frame)
		if claiming then
			return
		end
		local remote = ReplicatedStorage:FindFirstChild(NetworkProtocol.Names.CLAIM_MISSION)
		if not (remote and remote:IsA("RemoteFunction")) then
			notice(REFUSAL_DEFAULT)
			return
		end
		claiming = mission.id
		wallet.hold()
		-- Les billets partent de la tuile cliquée, redessinée entre-temps : son emplacement est gardé
		local origin = UIKit.frame({
			Name = "Origin",
			BackgroundTransparency = 1,
			Position = tile.Position,
			Size = tile.Size,
			Parent = frame,
		})
		paint()
		task.spawn(function()
			local ok, reply = pcall(function()
				return (remote :: RemoteFunction):InvokeServer(mission.id)
			end)
			claiming = nil
			local answer = if ok and type(reply) == "table" then reply else {}
			if type(answer.dollars) == "number" and answer.dollars > 0 then
				wallet.celebrate(origin)
			else
				wallet.release(false)
			end
			if type(answer.crates) == "number" and answer.crates > 0 then
				notice(CRATE_NOTICE, nil, true)
			elseif answer.ok ~= true and not Rules.gavePayout(answer) then
				notice(REFUSALS[answer.reason] or REFUSAL_DEFAULT)
			end
			origin:Destroy()
			paint()
		end)
	end

	-- Cette méthode permet de dessiner une mission finie : toute la tuile est un bouton jaune incliné, avec le nom de la
	-- mission, RÉCUPÉRER et ses gains (dessous côte à côte, ou empilés sur un téléphone) ; éteint pendant l'écriture.
	local function readyTile(tile: Frame, entry: MissionRules.Entry, height: number)
		local waiting = claiming ~= nil
		local inset = PodiumRules.skewShift(height)
		local holder, fill = UIKit.slant({
			Name = "Claim",
			Color = if waiting then PC.Card2 else PC.Signal,
			Position = UDim2.fromOffset(inset / 2, 0),
			Size = UDim2.new(1, -inset, 0, height),
			ZIndex = 2,
			Parent = tile,
		})
		local ink = if waiting then PC.Text3 else PC.Ink
		local stacked = Rules.stacksClaim(scaleOf(frame))
		-- Marge des textes dans le parallélogramme : son bord haut gauche est rentré, comme son bord bas droit
		local pad = if stacked then 0 else TILE_PAD - 3
		local align = if stacked then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
		local nameHeight = if stacked then 0.36 else 0.48
		nameText(entry.mission, {
			css = TILE_NAME_CSS,
			TextColor3 = ink,
			TextXAlignment = align,
			Position = UDim2.fromOffset(pad, 0),
			Size = UDim2.new(1, -2 * pad, nameHeight, 0),
			ZIndex = 4,
			Parent = holder,
		})
		local label = UIKit.podiumText({
			Name = "Label",
			Text = "",
			css = CLAIM_CSS,
			kind = "display",
			TextColor3 = ink,
			TextXAlignment = align,
			Position = UDim2.new(0, pad, nameHeight, 0),
			Size = UDim2.new(1, -2 * pad, if stacked then 0.3 else 0.44, 0),
			ZIndex = 4,
			Parent = holder,
		})
		Locale.apply(label, "RÉCUPÉRER")
		gains(
			holder,
			entry.mission,
			ink,
			if stacked then Enum.HorizontalAlignment.Center else Enum.HorizontalAlignment.Right,
			{
				Position = UDim2.new(0, pad, if stacked then 0.65 else nameHeight, 0),
				Size = UDim2.new(1, -2 * pad, if stacked then 0.33 else 0.44, 0),
			}
		)
		if waiting then
			return
		end
		local hit = UIKit.create("TextButton", {
			Name = "Hit",
			Text = "",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			ZIndex = 5,
			Parent = tile,
		})
		hit.MouseEnter:Connect(function()
			fill.BackgroundColor3 = PC.SignalHover
		end)
		hit.MouseLeave:Connect(function()
			fill.BackgroundColor3 = PC.Signal
		end)
		hit.Activated:Connect(function()
			claim(entry.mission, tile)
		end)
	end

	-- Cette méthode permet de dessiner une mission en cours (avancée, gains, barre) ou déjà récupérée (nom éteint).
	local function plainTile(tile: Frame, entry: MissionRules.Entry)
		local claimed = entry.state == "claimed"
		nameText(entry.mission, {
			css = TILE_NAME_CSS,
			TextColor3 = if claimed then PC.Text3 else PC.Text,
			Position = UDim2.fromOffset(TILE_PAD, 0),
			Size = UDim2.new(1, -2 * TILE_PAD, 0.5, 0),
			ZIndex = 3,
			Parent = tile,
		})
		local info = UIKit.podiumText({
			Name = "Count",
			Text = "",
			css = TILE_INFO_CSS,
			FontFace = PF.BodyBold,
			TextColor3 = if claimed then PC.Text3 else PC.Text2,
			Position = UDim2.new(0, TILE_PAD, 0.5, 0),
			Size = UDim2.new(1, -2 * TILE_PAD, 0.5, -BAR_HEIGHT),
			ZIndex = 3,
			Parent = tile,
		})
		if claimed then
			Locale.apply(info, "Récupéré ✓")
			return
		end
		info.Text = Rules.countText(entry)
		gains(tile, entry.mission, PC.Text, Enum.HorizontalAlignment.Right, {
			Position = UDim2.new(0, TILE_PAD, 0.5, 0),
			Size = UDim2.new(1, -2 * TILE_PAD, 0.5, -BAR_HEIGHT),
		})
		progressBar(tile, entry, UDim2.new(0, 0, 1, -BAR_HEIGHT), UDim2.new(1, 0, 0, BAR_HEIGHT))
	end

	function paint()
		local view = current()
		frame.Visible = view ~= nil
		if not view then
			drawnKey = nil
			onResize(0)
			return
		end
		local height = Rules.tileHeight(scaleOf(frame))
		local parts = { tostring(height), tostring(claiming), tostring(LocalLevel.crates("basic") > 0) }
		for _, entry in view.entries do
			table.insert(parts, entry.mission.id .. entry.count .. entry.state)
		end
		local key = table.concat(parts, "|")
		if key == drawnKey then
			return
		end
		drawnKey = key
		-- Cette méthode permet de donner la place de la n-ième tuile.
		local function place(tile: Frame, index: number)
			local col, row = (index - 1) % 2, (index - 1) // 2
			tile.Position = UDim2.fromOffset(col * (tileWidth + Rules.TILE_GAP), row * (height + Rules.TILE_GAP))
			tile.Size = UDim2.fromOffset(tileWidth, height)
		end
		clear(list)
		for index, entry in view.entries do
			local ready = entry.state == "ready"
			local tile = UIKit.frame({
				Name = entry.mission.id,
				BackgroundColor3 = PC.Card,
				BackgroundTransparency = if ready then 1 else 0,
				Parent = list,
			})
			place(tile, index)
			if ready then
				readyTile(tile, entry, height)
			else
				plainTile(tile, entry)
			end
		end
		place(bonus, #view.entries + 1)
		paintBonus(view.complete)
		local total = Rules.tilesHeight(#view.entries + (if bonus.Visible then 1 else 0), height)
		frame.Size = UDim2.fromOffset(width, total)
		onResize(total)
	end

	return {
		frame = frame,
		setActive = follow(frame, paint),
		countdown = function(): (string?, { [string]: any }?)
			local view = current()
			if not view then
				return nil, nil
			end
			return MissionRules.countdown(view.secondsLeft)
		end,
	}
end

-- ── Tab et fin de round ────────────────────────────────────────────────────

-- Cette méthode permet de poser l'en-tête d'une liste (« MISSIONS DU JOUR », et à droite « À RÉCUPÉRER AU MENU » si une
-- récompense attend) ; rend de quoi montrer ce rappel.
local function listHeader(parent: Frame, height: number, css: number, remindCss: number): (boolean) -> ()
	local label = UIKit.podiumText({
		Name = "Header",
		Text = "",
		css = css,
		kind = "display",
		FontFace = PF.DisplaySemi,
		Size = UDim2.new(0.6, 0, 0, height),
		ZIndex = 3,
		Parent = parent,
	})
	Locale.apply(label, "MISSIONS DU JOUR")
	local reminder = UIKit.podiumText({
		Name = "Reminder",
		Text = "",
		css = remindCss,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Signal,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0.6, 0, 0, height),
		ZIndex = 3,
		Parent = parent,
	})
	Locale.apply(reminder, "À RÉCUPÉRER AU MENU")
	return function(visible: boolean)
		reminder.Visible = visible
	end
end

-- Cette méthode permet de poser une mission dans une liste : nom à gauche, avancée à droite, barre dessous.
local function listEntry(parent: Frame, entry: MissionRules.Entry, css: number, position: UDim2, size: Vector2)
	local cell = UIKit.frame({
		Name = entry.mission.id,
		BackgroundTransparency = 1,
		Position = position,
		Size = UDim2.fromOffset(size.X, size.Y),
		ZIndex = 3,
		Parent = parent,
	})
	local done = entry.state ~= "open"
	local count = UIKit.podiumText({
		Name = "Count",
		Text = Rules.countText(entry),
		css = css,
		FontFace = PF.BodyBold,
		TextColor3 = if done then PC.Signal else PC.SubText,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.new(0, 0, 1, -BAR_HEIGHT),
		ZIndex = 3,
		Parent = cell,
	})
	local name = nameText(entry.mission, {
		css = css,
		Size = UDim2.new(1, 0, 1, -BAR_HEIGHT),
		ZIndex = 3,
		Parent = cell,
	})
	-- Le nom s'arrête avant l'avancée
	UIKit.fitWidth(
		UIKit.frame({ Name = "CountWidth", BackgroundTransparency = 1, Parent = cell }),
		count,
		0,
		function(width: number)
			name.Size = UDim2.new(1, -(width + 6), 1, -BAR_HEIGHT)
		end
	)
	progressBar(cell, entry, UDim2.new(0, 0, 1, -BAR_HEIGHT), UDim2.new(1, 0, 0, BAR_HEIGHT))
end

-- Cette méthode permet de construire la liste à gauche du classement de Tab : `right` px du milieu de l'écran à son bord
-- droit, `top` px du haut ; agrandie sur un téléphone, où les bords laissent de la place.
function MissionsPanel.board(parent: GuiObject, right: number, top: number): List
	local width = Rules.BOARD_WIDTH
	local frame = UIKit.frame({
		Name = "Missions",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(0.5, -right, 0, top),
		Size = UDim2.fromOffset(width, 0),
		Visible = false,
		ZIndex = 2,
		Parent = parent,
	})
	local grow = UIKit.create("UIScale", { Parent = frame })
	local remind = listHeader(frame, BOARD_HEAD, 21, 16)
	local rows = UIKit.frame({
		Name = "Rows",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, BOARD_HEAD),
		Size = UDim2.fromOffset(width, 0),
		ZIndex = 2,
		Parent = frame,
	})
	local bonus = UIKit.frame({
		Name = "Bonus",
		BackgroundColor3 = PC.Card,
		BackgroundTransparency = BOARD_INK,
		Size = UDim2.fromOffset(width, BOARD_TILE_HEIGHT),
		Visible = EconomyRules.SHOP_ENABLED,
		ZIndex = 2,
		Parent = frame,
	})
	local paintBonus = bonusCase(bonus)
	return {
		frame = frame,
		setActive = follow(frame, function()
			local view = current()
			frame.Visible = view ~= nil
			if not view then
				return
			end
			local scale = scaleOf(frame)
			local camera = workspace.CurrentCamera
			local screen = if camera then camera.ViewportSize.X / scale else UITheme.Podium.Width
			local factor = Rules.boardGrow(scale, screen / 2 - right - UITheme.Podium.Edge)
			grow.Scale = factor
			-- Rétrécissement annoncé à UIKit.fitWidth, qui ramène ses mesures en px de maquette
			frame:SetAttribute("FitScale", factor)
			clear(rows)
			for index, entry in view.entries do
				local y = (index - 1) * BOARD_ROW
				listEntry(rows, entry, BOARD_NAME_CSS, UDim2.fromOffset(0, y), Vector2.new(width, BOARD_ROW - 12))
			end
			remind(Rules.anyReady(view.entries))
			bonus.Position = UDim2.fromOffset(0, BOARD_HEAD + #view.entries * BOARD_ROW + BOARD_TILE_TOP)
			paintBonus(view.complete)
		end),
	}
end

-- Cette méthode permet de construire la rangée de missions de l'écran de fin de round (`width` px, placée par l'appelant) :
-- une colonne par mission ; sur un téléphone, seulement les deux qui se jouent, en plus grand.
function MissionsPanel.result(parent: GuiObject, width: number): List
	local frame = UIKit.frame({
		Name = "Missions",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(width, RESULT_SMALL.head + RESULT_SMALL.row),
		Visible = false,
		ZIndex = 2,
		Parent = parent,
	})
	local rows = UIKit.frame({
		Name = "Rows",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = frame,
	})
	return {
		frame = frame,
		setActive = follow(frame, function()
			local view = current()
			frame.Visible = view ~= nil
			if not view then
				return
			end
			local entries = Rules.resultEntries(view.entries, scaleOf(frame))
			local layout = if #entries < #view.entries then RESULT_SMALL else RESULT_LAYOUT
			local cell = (width - (#entries - 1) * RESULT_GAP) / #entries
			clear(rows)
			listHeader(rows, layout.head, layout.headCss, layout.remindCss)(Rules.anyReady(view.entries))
			for index, entry in entries do
				local x = (index - 1) * (cell + RESULT_GAP)
				listEntry(rows, entry, layout.nameCss, UDim2.fromOffset(x, layout.head), Vector2.new(cell, layout.row))
			end
		end),
	}
end

return MissionsPanel
