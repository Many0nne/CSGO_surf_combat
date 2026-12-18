-- Jouer (#523, refait en #772 étape 3 ; docs/ui.md « Jouer ») : page d'arrivée du menu, devant le décor teinté par la
-- rareté du sniper équipé et ton personnage en 3D (MenuScene, mode backdrop), avec derrière lui les membres du groupe
-- présents dans le lobby. Cotes de docs/ui/refonte/sources/Lobby.dc.html (bloc de 1280 x 720 centré, UIKit.menuBlock) :
-- colonne de gauche « Ton groupe » (ta ligne en os plein, hôte premier, photos de profil), « Tes stats » en haut à
-- droite (StatsCard), titre et phrase selon l'état du groupe (LobbyScreenRules.heading) avec LANCER à droite (seul bouton
-- ambre ; indisponible pour l'invité dont l'hôte est dans le lobby), puis les amis (onglets En ligne / Hors ligne,
-- cartes 5 par rangée qui défilent au-delà). Le bas de page (missions du jour, #731) reste vide tant que les missions
-- n'existent pas. Une action impossible garde son bouton indisponible ; au clic, son motif remplace la phrase 4 s.
-- L'hôte lance pour tous les membres présents dans le lobby ; un membre attend l'hôte tant que celui-ci y est.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SocialService = game:GetService("SocialService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local FriendRules = require(Shared:WaitForChild("FriendRules"))
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local FriendsProvider = require(script.Parent.Parent.systems.game.FriendsProvider)
local MenuScene = require(script.Parent.Parent.systems.game.MenuScene)
local MenuSceneRules = require(script.Parent.Parent.systems.game.MenuSceneRules)
local PartyClient = require(script.Parent.Parent.systems.game.PartyClient)
local LobbyScreenRules = require(script.Parent.LobbyScreenRules)
local StatsCard = require(script.Parent.StatsCard)
local UIKit = require(script.Parent.UIKit)
local UIKitRules = require(script.Parent.UIKitRules)

local C = UITheme.Colors
local F = UITheme.Fonts
local TS = UITheme.TextSize
local Motion = UITheme.Motion
local Rules = LobbyScreenRules

local LobbyScreen = {}

-- Cotes en px de maquette (bloc de 1280 x 720, sources/Lobby.dc.html)
-- stylua: ignore
local L = {
	ColumnX       = 40,   -- colonne « Ton groupe »
	ColumnY       = 84,
	ColumnWidth   = 248,
	ColumnGap     = 8,
	HeaderHeight  = 24,
	MemberHeight  = 72,
	MemberPadding = 12,
	MemberAvatar  = 48,
	MemberLine    = 24,   -- nom, puis état sur 20 px
	MemberState   = 20,
	InviteHeight  = 56,
	InviteVeil    = 0.65, -- Veil à 0,35
	LeaveHeight   = 44,
	StatsX        = 1060, -- « Tes stats »
	StatsY        = 84,
	MainX         = 328,  -- zone principale
	MainWidth     = 912,
	TitleY        = 318,  -- titre (ligne de 76) puis phrase (ligne de 28), LANCER calé sur leur bas
	TitleHeight   = 76,
	HintHeight    = 28,
	ButtonGap     = 24,   -- écart gardé entre le titre et LANCER
	FriendsY      = 434,  -- « Amis » et onglets, ligne de 40
	FriendsHead   = 40,
	TabHeight     = 36,
	TabPadding    = 12,
	TabGap        = 6,
	GridY         = 478,
	GridHeight    = 108,
	GridScroll    = 12,   -- place de la barre de défilement à droite des cartes
	CardHeight    = 104,
	CardGap       = 12,
	Columns       = 5,
	CardPadding   = 10,
	CardAvatar    = 40,
	CardLine      = 20,
	CardButton    = 44,
	CardVeil      = 0.4,  -- Veil à 0,6
	OfflineOpacity = 0.6,
	ScrollBar     = 4,
	-- Dégradés propres à Jouer (Veil) : haut 0,45 → 0 à 90 px, gauche 0,5 → 0 à 420 px, puis devant le personnage
	-- 0 à 250 px, 0,8 à 400, 0,94 à 480 et jusqu'en bas
	TopShade      = 0.45,
	TopShadeEnd   = 90,
	LeftShade     = 0.5,
	LeftShadeEnd  = 420,
	FloorStart    = 250,
	FloorMid      = 400,
	FloorMidShade = 0.8,
	FloorEnd      = 480,
	FloorShade    = 0.94,
}
local CARD_WIDTH = (L.MainWidth - (L.Columns - 1) * L.CardGap) / L.Columns -- 172,8 : 5 cartes sur 912 px
local BLEED = 4 -- px écran du dégradé du bas sous le bord de l'écran
local REFRESH_AFTER = 30 -- s avant de recharger la liste d'amis à la réouverture (GetFriendsOnline a un cache de 30 s)
local AVATAR_URL = "rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"
local INVITE_NOTICES = {
	refused = "Roblox refuse cette invitation",
	studio = "Invitation impossible dans Studio",
	failed = "Invitation impossible, réessaie",
}

type Shade = { frame: Frame, gradient: UIGradient }

local gui: ScreenGui
local page: UIKit.MenuBlock
local shades: Frame
local shadeFrames: { [string]: Shade } = {}
local groupColumn: Frame
local leaveButton: TextButton
local title: TextLabel
local hint: TextLabel
local launchButton: UIKit.Control
local friendTabs: UIKit.TabBar
local tabsHolder: Frame
local grid: ScrollingFrame
local gridNote: TextLabel
local callbacks: { onLaunch: () -> boolean }
local open = false
-- Entrée dans la manche en cours (LANCER, ou LANCER de l'hôte reçu) : plus aucune action du lobby jusqu'à sa réouverture,
-- les volets mettent un instant à couvrir l'écran
local launching = false
-- Liste d'amis chargée (nil : pas encore, ou en échec si `failed`), heure du chargement et numéro du dernier lancé
local friends: { FriendRules.Friend }? = nil
local friendsFailed = false
local friendsAt = -math.huge
local fetchGeneration = 0
local canInvite: boolean? = nil
local canInviteAsked = false
local friendTab = "online"
-- Amis invités depuis l'ouverture du lobby (prompt d'invitation de Roblox fermé avec eux) : « Invitation envoyée »
local invited: { [number]: boolean } = {}
-- Ce qui a servi à dessiner (groupe, cartes, membres en 3D) : refait seulement si cela change
local groupKey: string? = nil
local friendsKey: string? = nil
local figuresKey: string? = nil
-- Titre et phrase courants, et message ponctuel qui remplace la phrase (numéro du dernier)
local heading: LobbyScreenRules.Heading = { title = "Prêt en solo", hint = "Lance seul ou invite tes amis" }
local noticeGeneration = 0
local noticeShown = false

-- Cette méthode permet de créer un dégradé Veil lorsque Jouer se construit ; `rotation` 90 : de haut en bas, 0 : de
-- gauche à droite. Placé et réglé par placeShades.
local function makeShade(name: string, rotation: number): Shade
	local frame = UIKit.frame({ Name = name, BackgroundColor3 = C.Veil, BackgroundTransparency = 0, Parent = shades })
	local gradient = UIKit.create("UIGradient", { Rotation = rotation, Parent = frame })
	return { frame = frame, gradient = gradient }
end

-- Cette méthode permet de construire les dégradés propres à Jouer (haut, gauche, et le bas qui passe devant le
-- personnage) lorsque l'écran se construit.
local function buildShades(root: Instance)
	shades = UIKit.frame({ Name = "Shades", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = root })
	shadeFrames.top = makeShade("Top", 90)
	shadeFrames.left = makeShade("Left", 0)
	shadeFrames.floor = makeShade("Floor", 90)
end

-- Cette méthode permet de régler les arrêts d'un dégradé (px le long de son cadre de `length` px) lorsqu'il se cale.
local function setStops(shade: Shade, stops: { LobbyScreenRules.ShadeStop }, length: number)
	local keypoints = {}
	for _, point in Rules.shadePoints(stops, length) do
		table.insert(keypoints, NumberSequenceKeypoint.new(point[1], point[2]))
	end
	shade.gradient.Transparency = NumberSequence.new(keypoints)
end

-- Cette méthode permet de caler les dégradés sur le bloc (px écran) lorsque la fenêtre change : chacun est un seul cadre
-- qui part du bord de l'écran et garde sa valeur de bord hors du bloc (au-dessus pour le haut, à gauche pour la gauche,
-- en dessous pour le bas). Deux cadres bord à bord laissaient un filet du décor à leur jointure, un recouvrement un
-- filet sombre.
local function placeShades(layout: UIKitRules.MenuLayout)
	local s, x, y = layout.scale, math.max(0, layout.x), math.max(0, layout.y)
	local top, left, floor = shadeFrames.top, shadeFrames.left, shadeFrames.floor
	local topLength = y + L.TopShadeEnd * s
	top.frame.Size = UDim2.new(1, 0, 0, topLength)
	setStops(
		top,
		{ { at = 0, opacity = L.TopShade }, { at = y, opacity = L.TopShade }, { at = topLength, opacity = 0 } },
		topLength
	)
	local leftLength = x + L.LeftShadeEnd * s
	left.frame.Size = UDim2.new(0, leftLength, 1, 0)
	setStops(
		left,
		{ { at = 0, opacity = L.LeftShade }, { at = x, opacity = L.LeftShade }, { at = leftLength, opacity = 0 } },
		leftLength
	)
	local floorTop = layout.y + L.FloorStart * s
	-- Prolongé de BLEED px sous le bord de l'écran : arrêté pile au bord, sa dernière ligne de pixels laissait voir la rampe
	local floorLength = math.max(layout.canvasHeight - floorTop, (720 - L.FloorStart) * s) + BLEED
	floor.frame.Position = UDim2.fromOffset(0, floorTop)
	floor.frame.Size = UDim2.new(1, 0, 0, floorLength)
	setStops(floor, {
		{ at = 0, opacity = 0 },
		{ at = (L.FloorMid - L.FloorStart) * s, opacity = L.FloorMidShade },
		{ at = (L.FloorEnd - L.FloorStart) * s, opacity = L.FloorShade },
		{ at = floorLength, opacity = L.FloorShade },
	}, floorLength)
end

-- Cette méthode permet de poser la photo de profil Roblox d'un joueur (tête de l'avatar) lorsqu'une ligne du groupe ou
-- une carte d'ami se construit ; l'image arrive de Roblox sans appel bloquant (fond Night tant qu'elle charge, ou pour un
-- faux ami de Studio sans avatar).
local function avatar(parent: Instance, userId: number, size: number, props: { [string]: any }): ImageLabel
	local merged: { [string]: any } = {
		Name = "Avatar",
		Image = string.format(AVATAR_URL, userId),
		BackgroundColor3 = C.Night,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(size, size),
		Parent = parent,
	}
	for key, value in props do
		merged[key] = value
	end
	return UIKit.create("ImageLabel", merged)
end

-- Cette méthode permet de vider un conteneur (éléments d'interface seulement, pas sa mise en page) lorsqu'il se redessine.
local function clearItems(container: Instance, keep: { [Instance]: boolean }?)
	for _, child in container:GetChildren() do
		if child:IsA("GuiObject") and not (keep and keep[child]) then
			child:Destroy()
		end
	end
end

-- Cette méthode permet de mettre un nom dans un titre ou une phrase sans qu'il ne déborde (noms de 20 caractères, SPEC
-- section 11) : il est coupé par « … » jusqu'à ce que le texte tienne dans `width` px (TextBounds, police chargée).
local function fitName(
	label: TextLabel,
	produce: (args: { [string]: any }?) -> string,
	args: { [string]: any }?,
	width: number
)
	label.Text = produce(args)
	local name = args and args.name
	if type(name) ~= "string" or label.TextBounds.X <= width then
		return
	end
	for length = (utf8.len(name) or 0) - 1, 2, -1 do
		local fitted = table.clone(args :: { [string]: any })
		fitted.name = Rules.shortName(name, length)
		label.Text = produce(fitted)
		if label.TextBounds.X <= width then
			return
		end
	end
end

-- Cette méthode permet d'écrire le titre (capitales) et la phrase de l'état du groupe, dans la langue du joueur, lorsque
-- le groupe change ou que la langue change ; un message ponctuel en cours garde sa place.
local function paintHeading()
	local width = L.MainWidth - UIKit.KIT.ButtonSize.X - L.ButtonGap
	fitName(title, function(args)
		return Rules.upper(Locale.t(heading.title, args))
	end, heading.args, width)
	if not noticeShown then
		fitName(hint, function(args)
			return Locale.t(heading.hint, args)
		end, heading.args, width)
	end
end

-- Cette méthode permet de remplacer la phrase sous le titre par un message pendant 4 s (SPEC section 5 : action
-- impossible, invitation refusée, retour au menu expliqué), puis de remettre la phrase ; un nouveau message remplace le
-- précédent. `text` est le gabarit français, traduit.
function LobbyScreen.flash(text: string, args: { [string]: any }?)
	if not hint then
		return
	end
	noticeGeneration += 1
	local generation = noticeGeneration
	noticeShown = true
	hint.Text = Locale.t(text, args)
	task.delay(Rules.NOTICE_TIME, function()
		if generation == noticeGeneration then
			noticeShown = false
			paintHeading()
		end
	end)
end

-- Cette méthode permet de construire une ligne du groupe (72 px : photo, nom, état ; toi en os plein, texte Ground)
-- lorsque la colonne se dessine.
local function buildMemberRow(member: PartyClient.Member, count: number, order: number)
	local mine = member.isLocal
	local ink = if mine then C.Ground else C.Bone
	local row = UIKit.frame({
		Name = "Member" .. order,
		BackgroundColor3 = if mine then C.Bone else C.Veil,
		BackgroundTransparency = if mine then 0 else L.CardVeil,
		Size = UDim2.fromOffset(L.ColumnWidth, L.MemberHeight),
		LayoutOrder = 1 + order,
		Parent = groupColumn,
	})
	avatar(row, member.id, L.MemberAvatar, {
		Position = UDim2.fromOffset(L.MemberPadding, (L.MemberHeight - L.MemberAvatar) / 2),
	})
	local textX = L.MemberPadding * 2 + L.MemberAvatar
	local textTop = (L.MemberHeight - L.MemberLine - L.MemberState) / 2
	UIKit.text({
		Name = "Name",
		Text = "",
		FontFace = F.BodyBold,
		TextSize = TS.Label,
		TextColor3 = ink,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(textX, textTop),
		Size = UDim2.fromOffset(L.ColumnWidth - textX - L.MemberPadding, L.MemberLine),
		Parent = row,
	}).Text =
		member.name
	UIKit.text({
		Name = "State",
		Text = Rules.memberLabel(member, count),
		FontFace = F.BodySemi,
		TextSize = TS.Detail,
		TextColor3 = ink,
		Position = UDim2.fromOffset(textX, textTop + L.MemberLine),
		Size = UDim2.fromOffset(L.ColumnWidth - textX - L.MemberPadding, L.MemberState),
		Parent = row,
	})
end

-- Cette méthode permet d'écrire le titre, la phrase et l'état de LANCER et de « Quitter le groupe » lorsque le groupe
-- change : l'hôte lance pour tous, un membre attend l'hôte s'il est dans le lobby, sinon lance pour lui seul.
local function paintLaunch(members: { PartyClient.Member })
	local host: PartyClient.Member? = nil
	for _, member in members do
		if member.isHost then
			host = member
		end
	end
	local state = PartyClient.launchState()
	heading = Rules.heading(#members, host ~= nil and host.isLocal, state, host and host.presence, host and host.name)
	paintHeading()
	launchButton.setEnabled(state == "launch" and not launching)
	leaveButton.Visible = #members > 1
end

-- Cette méthode permet de montrer en 3D derrière ton personnage les membres du groupe présents dans le lobby, avec leur
-- sniper équipé (attributs répliqués de chaque joueur), lorsque le groupe ou leur équipement change.
local function paintFigures(members: { PartyClient.Member })
	local shown = Rules.shownMembers(members, MenuSceneRules.LOBBY_FRAME.PartyMax)
	local list: { MenuScene.PartyFigure } = {}
	local parts = {}
	for _, member in shown do
		local player = Players:GetPlayerByUserId(member.id)
		local tool, skin = nil, nil
		if player then
			tool, skin = MenuScene.sniperOf(player)
		end
		table.insert(list, { id = member.id, tool = tool, skin = skin })
		table.insert(parts, string.format("%d:%s:%s", member.id, tostring(tool), tostring(skin)))
	end
	local key = table.concat(parts, ";")
	if key == figuresKey then
		return
	end
	figuresKey = key
	MenuScene.setParty(list)
end

-- Cette méthode permet de dessiner le groupe (hôte premier, ta ligne en os plein, « Invite un ami ci-dessous », lien
-- « Quitter le groupe » à plusieurs) lorsque le lobby s'ouvre ou que le groupe change ; renvoie les ids des membres.
local function paintGroup(): { [number]: boolean }
	local members = PartyClient.members()
	local ids: { [number]: boolean } = {}
	local parts = {}
	for _, member in members do
		ids[member.id] = true
		table.insert(
			parts,
			string.format("%d:%s:%s:%s", member.id, member.presence, tostring(member.isHost), member.name)
		)
	end
	paintLaunch(members)
	paintFigures(members)
	local key = table.concat(parts, ";")
	if key == groupKey then
		return ids
	end
	groupKey = key
	for _, child in groupColumn:GetChildren() do
		if child:IsA("GuiObject") and string.sub(child.Name, 1, 6) == "Member" then
			child:Destroy()
		end
	end
	for order, member in members do
		buildMemberRow(member, #members, order)
	end
	return ids
end

-- Cette méthode permet de lancer l'action d'une carte d'ami lorsque le joueur clique Inviter ou Rejoindre.
local function act(friend: FriendRules.Friend, action: FriendRules.Action)
	if launching then
		return
	end
	if action == "follow" then
		PartyClient.follow(friend.id, friend.status == "game")
		return
	end
	task.spawn(function()
		local result = FriendsProvider.invite(friend.id)
		local text = INVITE_NOTICES[result]
		if text then
			LobbyScreen.flash(text)
		end
	end)
end

-- Cette méthode permet de construire une carte d'ami (photo, nom, statut, et dessous son action en bouton secondaire,
-- « Invitation envoyée », ou rien hors ligne) à la place `index` de la grille lorsque la liste se dessine.
local function buildCard(friend: FriendRules.Friend, index: number, ctx: FriendRules.Context)
	local column = (index - 1) % L.Columns
	local rowIndex = (index - 1) // L.Columns
	local offline = friend.status == "offline"
	local fade = if offline then 1 - L.OfflineOpacity else 0
	local card = UIKit.frame({
		Name = "Friend" .. index,
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = UIKitRules.withOpacity(L.CardVeil, if offline then L.OfflineOpacity else 1),
		Position = UDim2.fromOffset(column * (CARD_WIDTH + L.CardGap), rowIndex * (L.CardHeight + L.CardGap)),
		Size = UDim2.fromOffset(CARD_WIDTH, L.CardHeight),
		Parent = grid,
	})
	avatar(card, friend.id, L.CardAvatar, {
		Position = UDim2.fromOffset(L.CardPadding, L.CardPadding),
		ImageTransparency = fade,
		BackgroundTransparency = fade,
	})
	local textX = L.CardPadding * 2 + L.CardAvatar
	UIKit.text({
		Name = "Name",
		Text = "",
		FontFace = F.BodyBold,
		TextSize = TS.Label,
		TextColor3 = C.Bone,
		TextTransparency = fade,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(textX, L.CardPadding),
		Size = UDim2.fromOffset(CARD_WIDTH - textX - L.CardPadding / 2, L.CardLine),
		Parent = card,
	}).Text =
		friend.name
	UIKit.text({
		Name = "Status",
		Text = FriendRules.STATUS_LABELS[friend.status],
		FontFace = F.BodySemi,
		TextSize = TS.Detail,
		TextColor3 = C.TextSoft,
		TextTransparency = fade,
		Position = UDim2.fromOffset(textX, L.CardPadding + L.CardLine),
		Size = UDim2.fromOffset(CARD_WIDTH - textX - L.CardPadding / 2, L.CardLine),
		Parent = card,
	})
	if offline then
		return
	end
	if invited[friend.id] then
		UIKit.text({
			Name = "Invited",
			Text = "Invitation envoyée",
			FontFace = F.Body,
			TextSize = TS.Detail,
			TextColor3 = C.TextSoft,
			TextXAlignment = Enum.TextXAlignment.Center,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, L.CardButton),
			Parent = card,
		})
		return
	end
	local action, enabled, reason = FriendRules.action(friend, ctx)
	if not action then
		return
	end
	local button = UIKit.secondaryButton(card, if action == "invite" then "Inviter" else "Rejoindre", {
		Name = "Action",
		FontFace = F.BodyBold,
		TextSize = TS.Label,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, L.CardButton),
	})
	button.setEnabled(enabled)
	button.onActivated(function()
		act(friend, action)
	end)
	-- Indisponible : le clic montre le motif à la place de la phrase (SPEC section 5), sans agir
	button.Instance.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		local isClick = kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
		if isClick and not enabled and reason then
			local text = Rules.reasonText(action, reason)
			if text then
				LobbyScreen.flash(text)
			end
		end
	end)
end

-- Cette méthode permet de dessiner les onglets (nombre d'amis en ligne et hors ligne) et les cartes de l'onglet ouvert
-- (messages de chargement, d'absence ou d'échec) lorsque la liste arrive, que le groupe change ou que l'onglet change.
local function paintFriends(partyIds: { [number]: boolean })
	local ids = {}
	for id in partyIds do
		table.insert(ids, id)
	end
	table.sort(ids)
	local invitedIds = {}
	for id in invited do
		table.insert(invitedIds, id)
	end
	table.sort(invitedIds)
	local serverFull = #Players:GetPlayers() >= Players.MaxPlayers
	local key = string.format(
		"%s|%s|%s|%s|%s|%s|%s|%s",
		tostring(friends),
		table.concat(ids, ","),
		tostring(canInvite),
		tostring(serverFull),
		tostring(friendsFailed),
		friendTab,
		table.concat(invitedIds, ","),
		Locale.get()
	)
	if key == friendsKey then
		return
	end
	friendsKey = key
	clearItems(grid)
	local list = friends
	local online, offline = Rules.friendTabs(list or {}, partyIds)
	for _, tab in tabsHolder:GetDescendants() do
		if tab:IsA("TextLabel") and tab.Name == "Count" then
			local id = tab.Parent and tab.Parent.Name
			tab.Text = tostring(if id == "Tab_online" then #online else #offline)
		end
	end
	if not list then
		Locale.apply(gridNote, if friendsFailed then "Liste d'amis indisponible" else "Chargement des amis…")
		gridNote.Visible = true
		grid.CanvasSize = UDim2.fromOffset(0, 0)
		return
	end
	local shown = if friendTab == "online" then online else offline
	Locale.apply(gridNote, "Aucun ami à afficher")
	gridNote.Visible = #shown == 0
	local ctx: FriendRules.Context = {
		studio = RunService:IsStudio(),
		canInvite = canInvite,
		serverFull = serverFull,
		partyIds = partyIds,
	}
	for index, friend in shown do
		buildCard(friend, index, ctx)
	end
	local rows = math.ceil(#shown / L.Columns)
	grid.CanvasSize = UDim2.fromOffset(0, math.max(0, rows * (L.CardHeight + L.CardGap) - L.CardGap))
end

-- Cette méthode permet de tout redessiner (groupe, puis amis qui en dépendent) lorsque le lobby s'ouvre, que le groupe
-- change ou que la liste d'amis arrive.
local function paint()
	if not open then
		return
	end
	paintFriends(paintGroup())
end

-- Cette méthode permet de recharger la liste d'amis à part (appels web) lorsque le lobby s'ouvre et qu'elle date ; seul
-- le dernier chargement lancé est retenu.
local function refreshFriends()
	fetchGeneration += 1
	local generation = fetchGeneration
	friendsAt = os.clock()
	task.spawn(function()
		if not canInviteAsked then
			canInviteAsked = true
			canInvite = FriendsProvider.canInvite()
		end
		local list = FriendsProvider.fetch()
		if generation ~= fetchGeneration then
			return
		end
		if list then
			friends, friendsFailed = list, false
		elseif not friends then
			-- Échec sans liste précédente : la garder sinon
			friendsFailed = true
		end
		paint()
	end)
end

-- Cette méthode permet de construire la colonne « Ton groupe » (titre, lignes des membres refaites par paintGroup,
-- « Invite un ami ci-dessous », lien « Quitter le groupe ») lorsque l'écran se construit.
local function buildColumn(block: Frame)
	groupColumn = UIKit.frame({
		Name = "Group",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.ColumnX, L.ColumnY),
		Size = UDim2.fromOffset(L.ColumnWidth, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Parent = block,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, L.ColumnGap),
		Parent = groupColumn,
	})
	UIKit.text({
		Name = "Header",
		Text = "Ton groupe",
		FontFace = F.BodyBold,
		TextSize = TS.Detail,
		TextColor3 = C.TextSoft,
		Size = UDim2.fromOffset(L.ColumnWidth, L.HeaderHeight),
		LayoutOrder = 0,
		Parent = groupColumn,
	})
	local invite = UIKit.frame({
		Name = "InviteHint",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = L.InviteVeil,
		Size = UDim2.fromOffset(L.ColumnWidth, L.InviteHeight),
		LayoutOrder = 100,
		Parent = groupColumn,
	})
	UIKit.text({
		Name = "Label",
		Text = "Invite un ami ci-dessous",
		FontFace = F.Body,
		TextSize = TS.Detail,
		TextColor3 = C.TextSoft,
		Position = UDim2.fromOffset(L.MemberPadding, 0),
		Size = UDim2.new(1, -2 * L.MemberPadding, 1, 0),
		Parent = invite,
	})
	-- « Quitter le groupe » : lien texte (TextSoft, os au survol), zone de 44 px
	leaveButton = UIKit.button({
		Name = "Leave",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(L.ColumnWidth, L.LeaveHeight),
		LayoutOrder = 101,
		Visible = false,
		Parent = groupColumn,
	})
	local leaveLabel = UIKit.text({
		Name = "Label",
		Text = "Quitter le groupe",
		FontFace = F.BodySemi,
		TextSize = TS.Label,
		TextColor3 = C.TextSoft,
		Size = UDim2.fromScale(1, 1),
		Parent = leaveButton,
	})
	UIKit.setFocusRing(leaveButton)
	UIKit.bindStates(leaveButton, function(state)
		leaveLabel.TextColor3 = UIKitRules.tabColor(state, false)
	end)
	leaveButton.Activated:Connect(function()
		if not launching then
			PartyClient.leave()
		end
	end)
end

-- Cette méthode permet de construire le titre, la phrase et LANCER (bouton principal, calé sur le bas de la phrase)
-- lorsque l'écran se construit.
local function buildHeading(block: Frame)
	title = UIKit.text({
		Name = "Title",
		Text = "",
		FontFace = F.Display,
		TextSize = TS.NameMin,
		TextColor3 = C.Bone,
		Position = UDim2.fromOffset(L.MainX, L.TitleY),
		Size = UDim2.fromOffset(L.MainWidth - UIKit.KIT.ButtonSize.X - L.ButtonGap, L.TitleHeight),
		Parent = block,
	})
	hint = UIKit.text({
		Name = "Hint",
		Text = "",
		FontFace = F.BodySemi,
		TextSize = TS.Phrase,
		TextColor3 = C.Bone,
		Position = UDim2.fromOffset(L.MainX, L.TitleY + L.TitleHeight),
		Size = UDim2.fromOffset(L.MainWidth - UIKit.KIT.ButtonSize.X - L.ButtonGap, L.HintHeight),
		Parent = block,
	})
	local bottom = L.TitleY + L.TitleHeight + L.HintHeight
	local size = UIKit.KIT.ButtonSize
	launchButton = UIKit.primaryButton(block, "LANCER", {
		Name = "Launch",
		Position = UDim2.fromOffset(L.MainX + L.MainWidth - size.X, bottom - size.Y),
	})
	launchButton.onActivated(function()
		if launching or PartyClient.launchState() ~= "launch" then
			return
		end
		-- Entrée dans la manche d'abord : le serveur ne tire les membres du lobby que si le lanceur y entre vraiment
		if callbacks.onLaunch() then
			LobbyScreen.lock()
			PartyClient.launch()
		end
	end)
	Locale.onChanged(paintHeading)
end

-- Cette méthode permet de construire « Amis », ses onglets En ligne / Hors ligne (nombre en TextSoft, trait os sous
-- l'onglet ouvert) et la grille de cartes (une rangée visible, défilement vertical au-delà de cinq) lorsque l'écran se
-- construit.
local function buildFriends(block: Frame)
	local head = UIKit.frame({
		Name = "FriendsHead",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.MainX, L.FriendsY),
		Size = UDim2.fromOffset(L.MainWidth, L.FriendsHead),
		Parent = block,
	})
	UIKit.text({
		Name = "Title",
		Text = "Amis",
		FontFace = F.BodyBold,
		TextSize = TS.Label,
		TextColor3 = C.Bone,
		Size = UDim2.new(0, 200, 1, 0),
		Parent = head,
	})
	tabsHolder = UIKit.frame({
		Name = "Tabs",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, L.TabHeight),
		Parent = head,
	})
	friendTabs = UIKit.tabs(tabsHolder, {
		{ id = "online", label = "En ligne", count = 0 },
		{ id = "offline", label = "Hors ligne", count = 0 },
	}, {
		height = L.TabHeight,
		padding = L.TabPadding,
		gap = L.TabGap,
		textSize = TS.Detail,
		underlineY = L.TabHeight - UIKit.KIT.Ring,
		underlineFull = true,
		itemGap = 5,
		countFont = F.BodySemi,
	})
	friendTabs.setActive(friendTab)
	friendTabs.onSelect(function(id: string)
		if id ~= friendTab then
			friendTab = id
			friendTabs.setActive(id)
			grid.CanvasPosition = Vector2.zero
			paint()
		end
	end)
	grid = UIKit.create("ScrollingFrame", {
		Name = "Friends",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(L.MainX, L.GridY),
		Size = UDim2.fromOffset(L.MainWidth + L.GridScroll, L.GridHeight),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = L.ScrollBar,
		ScrollBarImageColor3 = C.Bone,
		CanvasSize = UDim2.fromOffset(0, 0),
		Parent = block,
	})
	gridNote = UIKit.text({
		Name = "FriendsNote",
		Text = "",
		FontFace = F.BodySemi,
		TextSize = TS.Detail,
		TextColor3 = C.TextSoft,
		Position = UDim2.fromOffset(L.MainX, L.GridY),
		Size = UDim2.fromOffset(L.MainWidth, L.CardLine * 2),
		Visible = false,
		Parent = block,
	})
end

-- Cette méthode permet de suivre l'équipement des autres joueurs (attribut `EquippedItems`) lorsqu'ils arrivent : un
-- membre montré en 3D change d'arme avec eux.
local function watchEquipment(player: Player)
	player:GetAttributeChangedSignal(InventoryRules.EQUIPPED_ATTRIBUTE):Connect(function()
		if open then
			paint()
		end
	end)
end

-- Cette méthode permet de construire Jouer lorsque le client démarre (ScreenGui sous la barre du haut du menu, dégradés
-- et bloc centré) : `onLaunch` (LANCER, entrée dans la manche).
function LobbyScreen.init(handlers: { onLaunch: () -> boolean })
	callbacks = handlers
	gui = UIKit.create("ScreenGui", {
		Name = "LobbyScreen",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 2,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	buildShades(gui)
	page = UIKit.menuBlock(gui)
	page.onLayout(placeShades)
	local block = page.block
	buildColumn(block)
	StatsCard.build(block, UDim2.fromOffset(L.StatsX, L.StatsY))
	buildHeading(block)
	buildFriends(block)

	PartyClient.onChanged(paint)
	-- Cette méthode permet de recalculer le statut « sur ce serveur » des amis lorsqu'un joueur arrive ou part pendant
	-- que le lobby est ouvert, sur la dernière liste lue (sans rappeler Roblox).
	local function onPlayersChanged()
		if open and friends then
			friends = FriendsProvider.remerge() or friends
			paint()
		end
	end
	for _, player in Players:GetPlayers() do
		watchEquipment(player)
	end
	Players.PlayerAdded:Connect(function(player)
		watchEquipment(player)
		onPlayersChanged()
	end)
	Players.PlayerRemoving:Connect(function()
		-- Après les autres abonnés : le joueur qui part est alors marqué comme partant (FriendsProvider)
		task.defer(onPlayersChanged)
	end)
	Players.LocalPlayer:GetAttributeChangedSignal(FriendRules.DEBUG_ATTRIBUTE):Connect(function()
		if open then
			refreshFriends()
		end
	end)
	-- Prompt d'invitation de Roblox fermé : les amis vraiment invités passent à « Invitation envoyée »
	SocialService.GameInvitePromptClosed:Connect(function(player: Instance, recipientIds: { number })
		if player ~= Players.LocalPlayer then
			return
		end
		for _, id in recipientIds do
			invited[id] = true
		end
		paint()
	end)
end

-- Cette méthode permet d'ouvrir Jouer lorsque le joueur clique JOUER ou arrive au menu (`instant` : sans fondu, à
-- l'ouverture du menu) : le serveur le note dans le lobby (ses amis le voient, l'hôte le fait entrer), la liste d'amis
-- est rechargée si elle date.
function LobbyScreen.show(instant: boolean?)
	if not gui then
		return
	end
	open = true
	launching = false
	invited = {}
	groupKey, friendsKey, figuresKey = nil, nil, nil
	PartyClient.open()
	gui.Enabled = true
	page.Instance.Interactable = true
	paint()
	if not instant then
		UIKit.fadeIn(shades, Motion.Enter)
		UIKit.reveal(page.Instance, 0, 12)
	end
	if os.clock() - friendsAt >= REFRESH_AFTER then
		refreshFriends()
	end
end

-- Cette méthode permet de fermer Jouer lorsque le joueur va sur une autre page du menu (fondu de sortie) ; `silent`
-- lorsque c'est l'entrée dans la manche (LANCER, enchaînement, sous les volets : masqué d'un coup) : le serveur sait
-- déjà qu'il est en partie.
function LobbyScreen.hide(silent: boolean?)
	if not gui or not open then
		return
	end
	open = false
	figuresKey = nil
	if not silent then
		PartyClient.close()
	end
	if silent then
		gui.Enabled = false
		return
	end
	page.Instance.Interactable = false
	UIKit.fadeOut(shades, Motion.Exit)
	UIKit.fadeOut(page.Instance, Motion.Exit, function()
		if not open then
			gui.Enabled = false
		end
	end)
end

-- Cette méthode permet de bloquer les actions du lobby lorsque le joueur entre dans la manche (LANCER, ou LANCER de
-- l'hôte reçu) : les volets mettent un instant à couvrir l'écran ; levé à la prochaine ouverture.
function LobbyScreen.lock()
	launching = true
	if launchButton then
		launchButton.setEnabled(false)
	end
end

-- Cette méthode permet de savoir si le lobby est ouvert lorsque l'hôte lance (seul un joueur du lobby entre dans la
-- manche avec lui).
function LobbyScreen.isOpen(): boolean
	return open
end

return LobbyScreen
