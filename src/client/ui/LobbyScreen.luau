-- Lobby (#523), page d'arrivée du menu (onglet JOUER), charte « Podium » (maquette E-Accueil, docs/ui.md « Lobby ») :
-- fond d'encre opaque ; colonne à gauche (LOBBY, GROUPE n / max avec ses places inclinées : hôte en blanc et pastille
-- HÔTE, membres, amis invités en attente, places libres en pointillés ; AMIS n EN LIGNE et lignes à filet de couleur
-- d'état avec INVITER ou REJOINDRE ; MISSIONS DU JOUR en bas, #731, MissionsPanel) ; grand bloc bleu rayé « SURF FFA » à droite, loadout équipé rendu par ViewportFrame
-- (sniper au-dessus, couteau dessous) et bandeau TON LOADOUT · MODIFIER (mène à l'Inventaire), mode, 5 statistiques et
-- LANCER. Logique du groupe (PartyClient, PartyRules) et des amis (FriendsProvider, FriendRules) inchangée : l'hôte
-- lance pour tous les membres présents dans le lobby ; un membre attend l'hôte tant que celui-ci est dans le lobby.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SocialService = game:GetService("SocialService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local FriendRules = require(Shared:WaitForChild("FriendRules"))
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local PartyRules = require(Shared:WaitForChild("PartyRules"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local FriendsProvider = require(script.Parent.Parent.systems.game.FriendsProvider)
local PartyClient = require(script.Parent.Parent.systems.game.PartyClient)
local LocalInventory = require(script.Parent.Parent.systems.inventory.LocalInventory)
local LobbyRules = require(script.Parent.LobbyRules)
local MissionsPanel = require(script.Parent.MissionsPanel)
local PodiumRules = require(script.Parent.PodiumRules)
local StatsCard = require(script.Parent.StatsCard)
local UIKit = require(script.Parent.UIKit)
local WeaponLabels = require(script.Parent.WeaponLabels)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local LobbyScreen = {}

-- Cotes de la maquette (px à 1080p, E-Accueil.html) ; colonne : relatives à son haut (x 48, y 126)
local COLUMN_WIDTH = 732
local COLUMN_BOTTOM = 24 -- la colonne finit à 24 px du bas (126 + 930 = 1056)
local TITLE_CSS = 51
local TITLE_CENTER = 26 -- centre des capitales de LOBBY (interligne 1)
local SUB_CSS = 21
local SUB_GAP = 18
local SUB_CENTER = 38 -- même ligne de base que le titre
local HEADER_CSS = 21
local HEADER_HEIGHT = 31
local GROUP_TOP = 75 -- titre (51) + 24
local SLOTS_TOP = GROUP_TOP + HEADER_HEIGHT + 15
local SLOT_HEIGHT = 108
local SLOT_GAP = 12
local SLOT_INSET = 9
local SLOT_AVATAR = 48
local SLOT_NAME_CSS = 16
local SLOT_PLUS_CSS = 36
local SLOT_DASH = Vector2.new(6, 5) -- tiret, écart
local SLOT_DASH_THICKNESS = 1.5
local HOST_TAG_CSS = 16 -- 14 sur la maquette, plancher du texte
local SECTION_GAP = 24
local ROW_HEIGHT = 69
local ROW_GAP = 6
local ROW_RULE = 6
local ROW_AVATAR = 45
local ROW_GAP_X = 18
local ROW_PAD_RIGHT = 15
local ROW_NAME_CSS = 22
local ROW_STATUS_CSS = 18
local ROW_STATUS_WIDTH = 135
local ROW_BUTTON = Vector2.new(138, 45)
local ROW_BUTTON_CSS = 20
local NOTE_CSS = 20
local REASON_CSS = 16
local REASON_LINE = 22
local LEAVE_HEIGHT = 36
local LEAVE_PAD = 15
local LEAVE_CSS = 18
local LEAVE_GAP = 24
local MISSIONS_HEADER_GAP = 9 -- écart entre l'en-tête MISSIONS DU JOUR et ses tuiles
local COUNTDOWN_PERIOD = 20 -- s entre deux repeintes de « NOUVELLES DANS 9 H 12 »
local SCROLL_BAR = 4
local SCROLL_GAP = 8
-- Loadout (ancré au bord droit : right 60, top 138, 780 x 294) ; le rendu garde une marge, cadres agrandis de 9 %
local LOADOUT_RIGHT = 60
local LOADOUT_TOP = 138
local LOADOUT_SIZE = Vector2.new(780, 294)
local SNIPER = { pos = Vector2.new(30, 0), size = Vector2.new(750, 180), rotation = -7 }
-- Couteau : cadre de la maquette (225, 153, 345 x 123) réduit à 88 % et son centre remonté de 30 px, pour que l'anneau du Karambit
-- couché ne touche pas le bandeau TON LOADOUT (retour de relecture)
local KNIFE = { pos = Vector2.new(246, 130), size = Vector2.new(304, 108), rotation = -16 }
local ART_GROW = 1.09
local BANNER_PAD = Vector2.new(21, 9)
local BANNER_CSS = 20
local BANNER_GAP = 15
-- Mode et lancement (ancrés en bas à droite : right 66, bottom 54, 900 de large), du bas vers le haut
local MODE_RIGHT = 66
local MODE_WIDTH = 900
local LAUNCH_BOTTOM = 54
local LAUNCH_HEIGHT = 96
local LAUNCH_PAD = 78
local LAUNCH_CSS = 45
local LAUNCH_SHADOW = 9
local HINT_CSS = 20
local HINT_GAP = 33
local STATS_BOTTOM = LAUNCH_BOTTOM + LAUNCH_HEIGHT + 33
local SUBTITLE_CSS = 27
local SUBTITLE_HEIGHT = 32
local SUBTITLE_BOTTOM = STATS_BOTTOM + StatsCard.Height + 30
local TITLE_BIG_CSS = 168
local TITLE_BIG_HEIGHT = math.floor(TITLE_BIG_CSS * 0.9 + 0.5)
local TITLE_BIG_BOTTOM = SUBTITLE_BOTTOM + SUBTITLE_HEIGHT + 6
local TITLE_BIG_SHADOW = 6
-- « SURF FFA » en image (#802) : Roblox ne dessine pas un texte au-delà d'environ 100 px, l'agrandir par une UIScale
-- étirait une image de 100 px (flou). Image publiée (assets/ui/lobby/titre_surf_ffa.png, Decal 97465250971967 dont
-- l'image, seule affichable par une ImageLabel, est 95959383440610), faite
-- par tools/ui/make_title_image.py : Oswald 700 blanc, 3 fois la maquette, les deux mots empilés (1024 px au plus) ;
-- chaque lettre posée dans la ligne du titre (px de maquette) où le TextLabel d'avant la dessinait : cotes liées à
-- MODE_WIDTH (900) et TITLE_BIG_HEIGHT, à regénérer s'ils changent (le titre déborde la ligne de 7 px en bas, ombre comprise).
local TITLE_IMAGE = "rbxassetid://95959383440610"
local TITLE_WORDS = {
	{
		rect = Vector2.new(0, 0),
		rectSize = Vector2.new(1020, 411),
		position = Vector2.new(288, 15),
		size = Vector2.new(340, 137),
	}, -- SURF
	{
		rect = Vector2.new(0, 423),
		rectSize = Vector2.new(648, 402),
		position = Vector2.new(682, 16),
		size = Vector2.new(216, 134),
	}, -- FFA
}
local CHIP_CSS = 20
local CHIP_HEIGHT = 36
local CHIP_PAD = 18
local CHIP_BOTTOM = TITLE_BIG_BOTTOM + TITLE_BIG_HEIGHT + 12
local SLAB_WORD = "SURF FFA"
-- Délai (s) après lequel la liste d'amis est rechargée à la réouverture du lobby (GetFriendsOnline a un cache de 30 s)
local REFRESH_AFTER = 30
-- Studio seulement : attribut du Player (`empty`, `failed`, `invited`, `longname`) qui force un état du lobby pour le
-- vérifier sans vrais amis (liste vide, indisponible, ami invité en attente, nom long)
local DEBUG_ATTRIBUTE = "DebugLobby"
local LONG_NAME = "UnPseudoVraimentLong"

local PRESENCE_LABELS = {
	lobby = "DANS LE LOBBY",
	game = "EN PARTIE",
	menu = "AU MENU",
}
local INVITE_NOTICES = {
	refused = "ROBLOX REFUSE CETTE INVITATION",
	studio = "INVITATION IMPOSSIBLE DANS STUDIO",
	failed = "INVITATION IMPOSSIBLE, RÉESSAIE",
}
local TONE_RULE = { success = PC.Success, offline = PC.OfflineRule, party = PC.Success }
local TONE_TEXT = { success = PC.Success, offline = PC.Offline, party = PC.Text2 }

type Handlers = {
	onLaunch: () -> boolean,
	onNotice: (text: string, args: { [string]: any }?, good: boolean?) -> (),
	onInventory: () -> (),
	reward: MissionsPanel.Wallet,
}

local gui: ScreenGui
local root: Frame
local callbacks: Handlers
local column: Frame
local slotsFrame: Frame
local groupCount: TextLabel
local leaveBox: Frame
local friendsHeader: Frame
local friendsCount: TextLabel
local friendsList: ScrollingFrame
local friendsNote: TextLabel
local reasonsLabel: TextLabel
local missionsHeader: Frame
local missionsCountdown: TextLabel
local missions: MissionsPanel.Tiles
local missionsHeight = 0 -- hauteur des tuiles de missions (0 : pas chargées)
local loadoutArt: Frame
local loadoutLine: TextLabel
local hintLabel: TextLabel
local launchFill: Frame
local launchLabel: TextLabel
local launchEnabled = false
local open = false
-- Entrée dans la manche en cours (LANCER, ou LANCER de l'hôte reçu) : plus aucune action du lobby jusqu'à sa réouverture,
-- les volets mettent un instant à couvrir l'écran
local launching = false
-- Liste d'amis chargée (nil : pas encore, ou en échec si `failed`), heure du chargement et numéro du dernier lancé
local friends: { FriendRules.Friend }? = nil
local friendsFailed = false
local friendsAt = -math.huge
local fetchGeneration = 0
-- Ce qui a servi à dessiner chaque partie (groupe, amis, loadout) : refaite seulement si cela change
local friendsKey: string? = nil
local groupKey: string? = nil
local loadoutKey: string? = nil
local canInvite: boolean? = nil
local canInviteAsked = false
-- Invitations envoyées (heure par id d'ami, GameInvitePromptClosed) : « INVITÉ ✓ » et place en attente dans le groupe
local sentAt: { [number]: number } = {}
local sentNames: { [number]: string } = {}
local slotRows = 1 -- rangées de places du groupe (6 places chacune)

-- Cette méthode permet de lire l'état de debug du lobby lorsque la liste se dessine (Studio seulement, nil ailleurs).
local function debugState(): string?
	if not RunService:IsStudio() then
		return nil
	end
	local value = Players.LocalPlayer:GetAttribute(DEBUG_ATTRIBUTE)
	return if type(value) == "string" then value else nil
end

-- Cette méthode permet de poser la photo de profil Roblox d'un joueur (tête de l'avatar) lorsqu'une place ou une ligne
-- d'ami se construit ; l'image arrive de Roblox sans appel bloquant (fond sombre tant qu'elle charge).
local function avatar(parent: Instance, userId: number, size: number, props: { [string]: any }): ImageLabel
	local merged: { [string]: any } = {
		Name = "Avatar",
		Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", userId),
		BackgroundColor3 = PC.Card2,
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(size, size),
		ZIndex = 2,
		Parent = parent,
	}
	for key, value in props do
		merged[key] = value
	end
	return UIKit.create("ImageLabel", merged)
end

-- Cette méthode permet de vider une liste (lignes seulement, pas sa mise en page) lorsqu'elle se redessine.
local function clearRows(list: Instance)
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

-- Cette méthode permet de poser un texte centré dans une place du groupe lorsqu'elle se construit.
local function slotText(parent: Instance, order: number, props: { [string]: any }): TextLabel
	local merged: { [string]: any } = {
		css = SLOT_NAME_CSS,
		FontFace = PF.BodyBold,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.new(1, -8, 0, 19),
		LayoutOrder = order,
		ZIndex = 2,
		Parent = parent,
	}
	for key, value in props do
		merged[key] = value
	end
	return UIKit.podiumText(merged)
end

-- Cette méthode permet de construire une place du groupe (membre, invité en attente ou libre) à sa position lorsque le
-- groupe se dessine : cadre incliné, contenu droit (avatar, nom, présence), pastille HÔTE en haut à gauche de l'hôte.
local function buildSlot(
	slot: LobbyRules.Slot,
	index: number,
	x: number,
	y: number,
	width: number,
	showPresence: boolean
)
	local host = slot.kind == "member" and slot.isHost == true
	local holder = UIKit.slant({
		Name = "Slot" .. index,
		Color = if host then PC.Text else PC.Card2,
		Transparency = if slot.kind == "free" then 1 else 0,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(width, SLOT_HEIGHT),
		Parent = slotsFrame,
	})
	if slot.kind ~= "member" then
		local pending = slot.kind == "pending"
		UIKit.dashedSlant(
			holder,
			Vector2.new(width, SLOT_HEIGHT),
			if pending then PC.Signal else PC.Text,
			if pending then 0.3 else 0.8,
			SLOT_DASH_THICKNESS,
			SLOT_DASH.X,
			SLOT_DASH.Y
		)
	end
	local content = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = holder,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 4),
		Parent = content,
	})
	if slot.kind == "free" then
		UIKit.podiumText({
			Name = "Plus",
			Text = "+",
			css = SLOT_PLUS_CSS,
			kind = "display",
			TextColor3 = PC.Faint,
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.new(1, 0, 0, 30),
			LayoutOrder = 1,
			ZIndex = 2,
			Parent = content,
		})
		Locale.apply(slotText(content, 2, { Name = "Name", Text = "", TextColor3 = PC.Faint }), "Libre")
		return
	end
	avatar(content, slot.id :: number, SLOT_AVATAR, {
		BackgroundColor3 = if host then PC.SubText else PC.Card,
		LayoutOrder = 1,
	})
	slotText(content, 2, {
		Name = "Name",
		Text = slot.name or "",
		TextColor3 = if host then PC.Ink elseif slot.kind == "pending" then PC.Text2 else PC.Text,
	})
	local presence = if slot.kind == "pending"
		then "EN ATTENTE"
		elseif showPresence then PRESENCE_LABELS[slot.presence or "menu"]
		else nil
	if presence then
		Locale.apply(
			slotText(content, 3, {
				Name = "Presence",
				Text = "",
				FontFace = PF.Body,
				TextColor3 = if host then PC.Ink else PC.Text3,
				TextTransparency = if host then 0.35 else 0,
			}),
			presence
		)
	end
	if host then
		-- Pastille HÔTE au coin haut gauche du parallélogramme (son bord haut commence à la moitié du décalage)
		local tag = UIKit.frame({
			Name = "HostTag",
			BackgroundColor3 = PC.Signal,
			Position = UDim2.fromOffset(PodiumRules.skewShift(SLOT_HEIGHT) / 2, 0),
			Size = UDim2.fromOffset(0, 22),
			ZIndex = 3,
			Parent = holder,
		})
		local label = UIKit.podiumText({
			Name = "Label",
			Text = "",
			css = HOST_TAG_CSS,
			FontFace = PF.BodyBold,
			TextColor3 = PC.Ink,
			Position = UDim2.fromOffset(8, 0),
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromScale(0, 1),
			ZIndex = 3,
			Parent = tag,
		})
		Locale.apply(label, "HÔTE")
		UIKit.fitWidth(tag, label, 16)
	end
end

-- Cette méthode permet de placer la section AMIS sous les places du groupe, et les missions au pied de la colonne,
-- lorsque leur nombre de rangées, les raisons sous la liste ou la hauteur des missions changent.
local function placeFriends()
	local slotsHeight = slotRows * SLOT_HEIGHT + (slotRows - 1) * SLOT_GAP
	slotsFrame.Size = UDim2.fromOffset(COLUMN_WIDTH, slotsHeight)
	local top = SLOTS_TOP + slotsHeight + SECTION_GAP
	friendsHeader.Position = UDim2.fromOffset(0, top)
	local listTop = top + HEADER_HEIGHT + 15
	friendsList.Position = UDim2.fromOffset(0, listTop)
	friendsNote.Position = UDim2.fromOffset(0, listTop + 12)
	local reasons = reasonsLabel.Visible and reasonsLabel:GetAttribute("Lines") or 0
	local reserved = if type(reasons) == "number" and reasons > 0 then reasons * REASON_LINE + 10 else 0
	-- Missions du jour (#731) au pied de la colonne, sous les raisons : la liste d'amis défile dans ce qui reste
	local block = if missionsHeight > 0 then HEADER_HEIGHT + MISSIONS_HEADER_GAP + missionsHeight else 0
	missionsHeader.Visible = block > 0
	missionsHeader.Position = UDim2.new(0, 0, 1, -block)
	missions.frame.Position = UDim2.new(0, 0, 1, -missionsHeight)
	local missionsReserved = if block > 0 then block + SECTION_GAP else 0
	reasonsLabel.Position = UDim2.new(0, 0, 1, -missionsReserved)
	reserved += missionsReserved
	friendsList.Size = UDim2.new(0, COLUMN_WIDTH + SCROLL_GAP + SCROLL_BAR, 1, -(listTop + reserved))
end

-- Cette méthode permet d'écrire la ligne près de LANCER et l'état de LANCER et QUITTER LE GROUPE lorsque le groupe ou
-- les invitations changent : l'hôte lance pour tous, un membre attend l'hôte s'il est dans le lobby, sinon lance seul.
local function paintLaunch(members: { PartyClient.Member }, pendingCount: number)
	local host: PartyClient.Member? = nil
	for _, member in members do
		if member.isHost then
			host = member
		end
	end
	local state = PartyClient.launchState()
	local status, args =
		PartyRules.statusLine(#members, host ~= nil and host.isLocal, state, host and host.presence, host and host.name)
	local text, hintArgs = LobbyRules.launchHint(#members, pendingCount, status, args)
	Locale.apply(hintLabel, text, hintArgs)
	launchEnabled = state == "launch" and not launching
	launchFill.BackgroundColor3 = if launchEnabled then PC.Signal else PC.Card2
	launchLabel.TextColor3 = if launchEnabled then PC.Ink else PC.Text3
	leaveBox.Visible = #members > 1
end

-- Cette méthode permet de noter une invitation envoyée (heure, et nom de l'ami lu dans la liste à ce moment) lorsque
-- le prompt de Roblox se ferme sur ce destinataire ; le nom reste connu si la liste devient vide ou indisponible.
local function noteInvite(id: number)
	sentAt[id] = os.clock()
	local list: { FriendRules.Friend } = friends or {}
	for _, friend in list do
		if friend.id == id then
			sentNames[id] = friend.name
		end
	end
end

-- Cette méthode permet de lister les invitations en attente avec le nom de l'ami lorsque le groupe se dessine.
local function pendingFriends(partyIds: { [number]: boolean }): { LobbyRules.Pending }
	local pending = {}
	for _, id in LobbyRules.pendingIds(sentAt, os.clock(), partyIds) do
		table.insert(pending, { id = id, name = sentNames[id] or "…" })
	end
	return pending
end

-- Cette méthode permet de dessiner le groupe (places, compte n / max) lorsque le lobby s'ouvre, que le groupe change ou
-- qu'une invitation part ; renvoie les ids des membres.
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
	local pending = pendingFriends(ids)
	paintLaunch(members, #pending)
	local capacity = Players.MaxPlayers
	for _, friend in pending do
		table.insert(parts, "p" .. friend.id .. ":" .. friend.name)
	end
	-- Places refaites seulement si le groupe change (pas à chaque changement de présence d'un autre joueur du serveur)
	local key = table.concat(parts, ";") .. "|" .. capacity
	if key == groupKey then
		return ids
	end
	groupKey = key
	groupCount.Text = string.format("%d / %d", #members, capacity)
	clearRows(slotsFrame)
	local list: { LobbyRules.Member } = {}
	for _, member in members do
		table.insert(list, member)
	end
	local slots = LobbyRules.slots(list, pending, capacity)
	-- 8 joueurs par serveur (place publiée) : 2 rangées de 4 ; Studio lit le défaut de MaxPlayers (60) : rangées de 6
	local perRow = LobbyRules.slotColumns(capacity)
	local width = (COLUMN_WIDTH - SLOT_INSET - (perRow - 1) * SLOT_GAP) / perRow
	for index, slot in slots do
		local col = (index - 1) % perRow
		local row = (index - 1) // perRow
		buildSlot(
			slot,
			index,
			SLOT_INSET + col * (width + SLOT_GAP),
			row * (SLOT_HEIGHT + SLOT_GAP),
			width,
			#members > 1
		)
	end
	slotRows = math.max(1, math.ceil(#slots / perRow))
	placeFriends()
	return ids
end

-- Cette méthode permet de lancer l'action d'une ligne d'ami lorsque le joueur clique INVITER ou REJOINDRE ; une
-- invitation n'est notée « envoyée » qu'à la fermeture du prompt de Roblox (destinataires réels).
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
		local notice = INVITE_NOTICES[result]
		if notice then
			callbacks.onNotice(notice)
		end
	end)
end

-- Cette méthode permet de poser le bouton incliné d'une ligne d'ami (INVITER, REJOINDRE, INVITÉ ✓) selon son style
-- lorsque la ligne se construit.
local function rowButton(
	row: Frame,
	friend: FriendRules.Friend,
	action: FriendRules.Action,
	style: LobbyRules.FriendStyle
)
	local kind = style.button
	local primary = kind == "primary"
	local holder, fill = UIKit.slant({
		Name = "Action",
		Color = if primary then PC.Signal else PC.Ink,
		Transparency = if primary then 0 else 1,
		Stroke = if primary
			then nil
			else {
				Color = PC.Text,
				Thickness = 1.5,
				Transparency = if kind == "ghost" then 0.65 else 0.85,
			},
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -ROW_PAD_RIGHT, 0.5, 0),
		Size = UDim2.fromOffset(ROW_BUTTON.X, ROW_BUTTON.Y),
		ZIndex = 2,
		Parent = row,
	})
	local label = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = ROW_BUTTON_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextColor3 = if primary
			then PC.Ink
			elseif kind == "ghost" then PC.Text
			elseif kind == "sent" then PC.Text2
			else PC.Text3,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = holder,
	})
	Locale.apply(label, style.buttonText or "")
	if kind == "disabled" then
		return
	end
	local hit = UIKit.create("TextButton", {
		Name = "Hit",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 4,
		Parent = holder,
	})
	hit.MouseEnter:Connect(function()
		if primary then
			fill.BackgroundColor3 = PC.SignalHover
		else
			fill.BackgroundTransparency = 0.9
			fill.BackgroundColor3 = PC.Text
		end
	end)
	hit.MouseLeave:Connect(function()
		if primary then
			fill.BackgroundColor3 = PC.Signal
		else
			fill.BackgroundTransparency = 1
		end
	end)
	hit.Activated:Connect(function()
		act(friend, action)
	end)
end

-- Cette méthode permet de construire une ligne d'ami (filet d'état, avatar, nom, statut, action) lorsque la liste se
-- dessine.
local function buildFriendRow(index: number, friend: FriendRules.Friend, ctx: FriendRules.Context)
	local inParty = ctx.partyIds[friend.id] == true
	local action, enabled = FriendRules.action(friend, ctx)
	local style = LobbyRules.friendStyle(friend.status, inParty, action, enabled, sentAt[friend.id] ~= nil)
	local row = UIKit.frame({
		Name = "Row" .. index,
		BackgroundColor3 = PC.Card,
		Position = UDim2.fromOffset(0, (index - 1) * (ROW_HEIGHT + ROW_GAP)),
		Size = UDim2.fromOffset(COLUMN_WIDTH, ROW_HEIGHT),
		Parent = friendsList,
	})
	row.MouseEnter:Connect(function()
		row.BackgroundColor3 = PC.CardHover
	end)
	row.MouseLeave:Connect(function()
		row.BackgroundColor3 = PC.Card
	end)
	UIKit.frame({
		Name = "Rule",
		BackgroundColor3 = TONE_RULE[style.tone],
		Size = UDim2.new(0, ROW_RULE, 1, 0),
		Parent = row,
	})
	local x = ROW_RULE + ROW_GAP_X
	avatar(row, friend.id, ROW_AVATAR, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, x, 0.5, 0),
	})
	x += ROW_AVATAR + ROW_GAP_X
	local statusX = COLUMN_WIDTH - ROW_PAD_RIGHT - ROW_BUTTON.X - ROW_GAP_X - ROW_STATUS_WIDTH
	UIKit.podiumText({
		Name = "Name",
		Text = friend.name,
		css = ROW_NAME_CSS,
		FontFace = PF.BodyBold,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(x, 0),
		Size = UDim2.new(0, statusX - ROW_GAP_X - x, 1, 0),
		Parent = row,
	})
	local status = UIKit.podiumText({
		Name = "Status",
		Text = "",
		css = ROW_STATUS_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = TONE_TEXT[style.tone],
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(statusX, 0),
		Size = UDim2.new(0, ROW_STATUS_WIDTH, 1, 0),
		Parent = row,
	})
	Locale.apply(status, FriendRules.statusLabel(friend, ctx))
	if action and style.button then
		rowButton(row, friend, action, style)
	end
end

-- Cette méthode permet d'écrire sous la liste les raisons des actions impossibles (une ligne chacune) lorsque la liste
-- se dessine ; la liste raccourcit d'autant.
local function paintReasons(reasons: { string })
	reasonsLabel.Visible = #reasons > 0
	reasonsLabel:SetAttribute("Lines", #reasons)
	reasonsLabel.Size = UDim2.fromOffset(COLUMN_WIDTH, #reasons * REASON_LINE)
	Locale.bind(reasonsLabel, function()
		local lines = {}
		for _, reason in reasons do
			table.insert(lines, Locale.t(reason))
		end
		return table.concat(lines, "\n")
	end)
end

-- Cette méthode permet de dessiner la liste d'amis (compte en ligne, lignes, raisons des actions impossibles) lorsqu'elle
-- est chargée, que le groupe change ou qu'une invitation part.
local function paintFriends(partyIds: { [number]: boolean })
	local ids = {}
	for id in partyIds do
		table.insert(ids, id)
	end
	table.sort(ids)
	local sent = {}
	for id in sentAt do
		table.insert(sent, id)
	end
	table.sort(sent)
	local key = string.format(
		"%s|%s|%s|%s|%s|%s",
		tostring(friends),
		table.concat(ids, ","),
		table.concat(sent, ","),
		tostring(canInvite),
		tostring(#Players:GetPlayers() >= Players.MaxPlayers),
		tostring(friendsFailed)
	)
	if key == friendsKey then
		return
	end
	friendsKey = key
	clearRows(friendsList)
	friendsList.CanvasSize = UDim2.fromOffset(0, 0)
	if not friends then
		Locale.apply(friendsNote, if friendsFailed then "LISTE D'AMIS INDISPONIBLE" else "CHARGEMENT DES AMIS…")
		friendsNote.Visible = true
		friendsCount.Visible = false
		paintReasons({})
		placeFriends()
		return
	end
	local list = friends :: { FriendRules.Friend }
	Locale.apply(friendsNote, "AUCUN AMI À AFFICHER")
	friendsNote.Visible = #list == 0
	friendsCount.Visible = #list > 0
	Locale.apply(friendsCount, "{n} EN LIGNE", { n = LobbyRules.onlineCount(list) })
	local ctx: FriendRules.Context = {
		studio = RunService:IsStudio(),
		canInvite = canInvite,
		serverFull = #Players:GetPlayers() >= Players.MaxPlayers,
		partyIds = partyIds,
	}
	for index, friend in list do
		buildFriendRow(index, friend, ctx)
	end
	friendsList.CanvasSize = UDim2.fromOffset(0, math.max(#list * (ROW_HEIGHT + ROW_GAP) - ROW_GAP, 0))
	paintReasons(FriendRules.reasons(list, ctx))
	-- Raisons : la liste raccourcit d'autant
	placeFriends()
end

-- Cette méthode permet de dessiner le loadout équipé (sniper et couteau rendus avec leur skin, ligne du bandeau)
-- lorsque le lobby s'ouvre ou que l'équipement change pendant qu'il est affiché ; rien n'est refait sans changement.
local function paintLoadout()
	local equipped = LocalInventory.equipped()
	local parts = {}
	local keyParts = {}
	for _, slot in InventoryRules.SLOTS do
		local loadout = equipped[slot]
		if loadout and loadout.weapon then
			local skin = WeaponLabels.skinName(loadout.skin)
			table.insert(parts, { weapon = WeaponLabels.weaponName(loadout.weapon), skin = skin })
			table.insert(keyParts, loadout.weapon .. ":" .. (loadout.skin or ""))
		else
			table.insert(keyParts, "-")
		end
	end
	loadoutLine.Text = LobbyRules.loadoutLine(parts)
	local key = table.concat(keyParts, ";")
	if key == loadoutKey then
		return
	end
	loadoutKey = key
	clearRows(loadoutArt)
	for index, spec in { SNIPER, KNIFE } do
		local loadout = equipped[InventoryRules.SLOTS[index]]
		if loadout and loadout.weapon then
			local size = spec.size * ART_GROW
			local holder = UIKit.frame({
				Name = InventoryRules.SLOTS[index],
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(spec.pos.X + spec.size.X / 2, spec.pos.Y + spec.size.Y / 2),
				Size = UDim2.fromOffset(size.X, size.Y),
				Rotation = spec.rotation,
				ZIndex = 3 - index,
				Parent = loadoutArt,
			})
			-- Canon à gauche comme la maquette ; couteau couché (Karambit debout dans WeaponProfile), comme l'Inventaire
			local viewport = UIKit.weaponSilhouette(
				holder,
				WeaponLabels.viewmodelOf(loadout.weapon),
				size.X / size.Y,
				true,
				loadout.skin,
				true,
				index == 2
			)
			UIKit.addEnvironmentSky(viewport)
		end
	end
end

-- Cette méthode permet de tout redessiner (groupe, puis amis qui en dépendent, loadout) lorsque le lobby s'ouvre, que le
-- groupe change, qu'une invitation part ou que la liste d'amis arrive ; rien tant que le lobby n'est pas affiché.
local function paint()
	if not open then
		return
	end
	paintFriends(paintGroup())
	paintLoadout()
end

-- Cette méthode permet d'appliquer l'état de debug du lobby (Studio) à la liste reçue lorsqu'elle arrive : vide,
-- indisponible, premier ami invité ou au nom long.
local function applyDebug(list: { FriendRules.Friend }?): ({ FriendRules.Friend }?, boolean)
	local state = debugState()
	if state == "failed" then
		return nil, true
	elseif state == "empty" then
		return {}, false
	end
	if list and state == "longname" and list[1] then
		local copy = table.clone(list)
		copy[1] = table.clone(copy[1])
		copy[1].name = LONG_NAME
		return copy, false
	end
	if list and state == "invited" then
		for _, friend in list do
			if friend.status ~= "here" then
				if not sentAt[friend.id] then
					noteInvite(friend.id)
				end
				break
			end
		end
	end
	return list, list == nil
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
		local shown, failed = applyDebug(list)
		if shown then
			friends, friendsFailed = shown, false
		elseif not friends or debugState() == "failed" then
			-- Échec sans liste précédente : la garder sinon
			friends, friendsFailed = nil, failed
		end
		paint()
	end)
end

-- Cette méthode permet de poser un en-tête de section (GROUPE, AMIS : Oswald 600 21, valeur grise à droite) lorsque la
-- colonne se construit ; renvoie le cadre, le libellé et la valeur.
local function sectionHeader(name: string, text: string, top: number): (Frame, TextLabel, TextLabel)
	local frame = UIKit.frame({
		Name = name,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, top),
		Size = UDim2.fromOffset(COLUMN_WIDTH, HEADER_HEIGHT),
		Parent = column,
	})
	local label = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = HEADER_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		Parent = frame,
	})
	Locale.apply(label, text)
	local value = UIKit.podiumText({
		Name = "Value",
		Text = "",
		css = HEADER_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextColor3 = PC.Text2,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, 300, 1, 0),
		Parent = frame,
	})
	return frame, label, value
end

-- Cette méthode permet d'écrire le temps restant avant les missions suivantes lorsque le lobby s'ouvre, que les missions
-- sont chargées ou que le temps passe.
local function paintCountdown()
	local text, args = missions.countdown()
	if text then
		Locale.apply(missionsCountdown, text, args)
	end
end

-- Cette méthode permet de construire la colonne de gauche (titre, groupe, amis, missions) lorsque l'écran se construit.
local function buildColumn()
	column = UIKit.frame({
		Name = "Column",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(P.Edge, P.ColumnTop),
		Size = UDim2.new(0, COLUMN_WIDTH + SCROLL_GAP + SCROLL_BAR, 1, -(P.ColumnTop + COLUMN_BOTTOM)),
		ZIndex = 3,
		Parent = root,
	})
	local title = UIKit.podiumText({
		Name = "Title",
		Text = "",
		css = TITLE_CSS,
		kind = "display",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(0, TITLE_CENTER),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, PodiumRules.lineHeight(TITLE_CSS, "display")),
		Parent = column,
	})
	Locale.apply(title, "LOBBY")
	local sub = UIKit.podiumText({
		Name = "Subtitle",
		Text = "",
		css = SUB_CSS,
		TextColor3 = PC.Text2,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(0, SUB_CENTER),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, PodiumRules.lineHeight(SUB_CSS, "body")),
		Parent = column,
	})
	Locale.apply(sub, "Invite tes amis ou lance seul")
	UIKit.fitWidth(
		UIKit.frame({ Name = "TitleWidth", BackgroundTransparency = 1, Parent = column }),
		title,
		0,
		function(width: number)
			sub.Position = UDim2.fromOffset(width + SUB_GAP, SUB_CENTER)
		end
	)
	local groupHeader, groupLabel
	groupHeader, groupLabel, groupCount = sectionHeader("GroupHeader", "GROUPE", GROUP_TOP)
	-- QUITTER LE GROUPE (à plusieurs) : bouton secondaire incliné après GROUPE
	local leaveFill: Frame
	leaveBox, leaveFill = UIKit.slant({
		Name = "Leave",
		Color = PC.Text,
		Transparency = 1,
		Stroke = { Color = PC.Text, Thickness = 1.5, Transparency = 0.6 },
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 120, 0.5, 0),
		Size = UDim2.fromOffset(2 * LEAVE_PAD, LEAVE_HEIGHT),
		Visible = false,
		Parent = groupHeader,
	})
	local leaveLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = LEAVE_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, LEAVE_HEIGHT),
		ZIndex = 2,
		Parent = leaveBox,
	})
	Locale.apply(leaveLabel, "QUITTER LE GROUPE")
	UIKit.fitWidth(leaveBox, leaveLabel, 2 * LEAVE_PAD)
	UIKit.fitWidth(
		UIKit.frame({ Name = "GroupWidth", BackgroundTransparency = 1, Parent = groupHeader }),
		groupLabel,
		0,
		function(width: number)
			leaveBox.Position = UDim2.new(0, width + LEAVE_GAP, 0.5, 0)
		end
	)
	local leaveHit = UIKit.create("TextButton", {
		Name = "Hit",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = leaveBox,
	})
	leaveHit.MouseEnter:Connect(function()
		leaveFill.BackgroundTransparency = 0.9
	end)
	leaveHit.MouseLeave:Connect(function()
		leaveFill.BackgroundTransparency = 1
	end)
	leaveHit.Activated:Connect(function()
		if not launching then
			PartyClient.leave()
		end
	end)
	slotsFrame = UIKit.frame({
		Name = "Slots",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, SLOTS_TOP),
		Size = UDim2.fromOffset(COLUMN_WIDTH, SLOT_HEIGHT),
		Parent = column,
	})
	local friendsLabel
	friendsHeader, friendsLabel, friendsCount = sectionHeader("FriendsHeader", "AMIS", 0)
	friendsLabel.Name = "Label"
	friendsList = UIKit.create("ScrollingFrame", {
		Name = "Friends",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = SCROLL_BAR,
		ScrollBarImageColor3 = PC.Text,
		ScrollBarImageTransparency = 0.75,
		CanvasSize = UDim2.fromOffset(0, 0),
		Parent = column,
	})
	friendsNote = UIKit.podiumText({
		Name = "FriendsNote",
		Text = "",
		css = NOTE_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Text2,
		Size = UDim2.fromOffset(COLUMN_WIDTH, 24),
		Parent = column,
	})
	reasonsLabel = UIKit.podiumText({
		Name = "Reasons",
		Text = "",
		css = REASON_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Text3,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromOffset(COLUMN_WIDTH, 0),
		Visible = false,
		Parent = column,
	})
	missionsHeader, _, missionsCountdown = sectionHeader("MissionsHeader", "MISSIONS DU JOUR", 0)
	missions = MissionsPanel.tiles(column, COLUMN_WIDTH, callbacks.reward, callbacks.onNotice, function(height: number)
		missionsHeight = height
		placeFriends()
		paintCountdown()
	end)
	placeFriends()
end

-- Cette méthode permet de construire le loadout (rendus, bandeau TON LOADOUT · MODIFIER →) en haut à droite du bloc
-- lorsque l'écran se construit ; un clic mène à l'Inventaire.
local function buildLoadout()
	local box = UIKit.frame({
		Name = "Loadout",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -LOADOUT_RIGHT, 0, LOADOUT_TOP),
		Size = UDim2.fromOffset(LOADOUT_SIZE.X, LOADOUT_SIZE.Y),
		ZIndex = 2,
		Parent = root,
	})
	loadoutArt = UIKit.frame({ Name = "Art", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = box })
	local banner = UIKit.slant({
		Name = "Banner",
		Color = PC.Ink,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(1, 1),
		Size = UDim2.fromOffset(2 * BANNER_PAD.X, 42),
		ZIndex = 4,
		Parent = box,
	})
	local content = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 5,
		Parent = banner,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, BANNER_GAP),
		Parent = content,
	})
	-- Cette méthode permet de poser un texte du bandeau (Roboto Condensed 700 20) lorsqu'il se construit.
	local function bannerText(order: number, color: Color3): TextLabel
		return UIKit.podiumText({
			Name = "Text" .. order,
			Text = "",
			css = BANNER_CSS,
			FontFace = PF.BodyBold,
			TextColor3 = color,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromScale(0, 1),
			LayoutOrder = order,
			ZIndex = 5,
			Parent = content,
		})
	end
	Locale.apply(bannerText(1, PC.Text2), "TON LOADOUT")
	loadoutLine = bannerText(2, PC.Text)
	local modify = bannerText(3, PC.Signal)
	Locale.apply(modify, "MODIFIER →")
	UIKit.fitWidth(banner, content, 2 * BANNER_PAD.X)
	local hit = UIKit.create("TextButton", {
		Name = "Hit",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 6,
		Parent = box,
	})
	hit.MouseEnter:Connect(function()
		modify.TextColor3 = PC.SignalHover
	end)
	hit.MouseLeave:Connect(function()
		modify.TextColor3 = PC.Signal
	end)
	hit.Activated:Connect(function()
		if not launching then
			callbacks.onInventory()
		end
	end)
end

-- Cette méthode permet de poser un élément du bloc « mode et lancement », ancré en bas à droite à `bottom` px du bas,
-- lorsque l'écran se construit.
local function modeAnchor(name: string, bottom: number, height: number): Frame
	return UIKit.frame({
		Name = name,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -MODE_RIGHT, 1, -bottom),
		Size = UDim2.fromOffset(MODE_WIDTH, height),
		ZIndex = 3,
		Parent = root,
	})
end

-- Cette méthode permet de construire le mode (pastille, SURF FFA, COMBAT DE SURF), les statistiques, la ligne d'état et
-- LANCER en bas à droite du bloc lorsque l'écran se construit.
local function buildMode()
	local chipRow = modeAnchor("ModeChip", CHIP_BOTTOM, CHIP_HEIGHT)
	local chip = UIKit.slant({
		Name = "Chip",
		Color = PC.Ink,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(2 * CHIP_PAD, CHIP_HEIGHT),
		Parent = chipRow,
	})
	local chipLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = CHIP_CSS,
		FontFace = PF.BodyBold,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, CHIP_HEIGHT),
		ZIndex = 2,
		Parent = chip,
	})
	Locale.apply(chipLabel, "MODE · FREE FOR ALL")
	UIKit.fitWidth(chip, chipLabel, 2 * CHIP_PAD)
	local titleRow = modeAnchor("ModeTitle", TITLE_BIG_BOTTOM, TITLE_BIG_HEIGHT)
	-- Ombre portée de la maquette (0 6px 0 noir à 25 %), sous le titre : la même image teinte d'encre
	for _, shadow in { true, false } do
		for index, word in TITLE_WORDS do
			UIKit.create("ImageLabel", {
				Name = (if shadow then "TitleShadow" else "Title") .. index,
				Image = TITLE_IMAGE,
				ImageRectOffset = word.rect,
				ImageRectSize = word.rectSize,
				ImageColor3 = if shadow then PC.Ink else PC.Text,
				ImageTransparency = if shadow then 0.75 else 0,
				BackgroundTransparency = 1,
				Position = UDim2.fromOffset(
					word.position.X,
					word.position.Y + (if shadow then TITLE_BIG_SHADOW else 0)
				),
				Size = UDim2.fromOffset(word.size.X, word.size.Y),
				ZIndex = if shadow then 1 else 2,
				Parent = titleRow,
			})
		end
	end
	local subtitle = UIKit.podiumText({
		Name = "Subtitle",
		Text = "",
		css = SUBTITLE_CSS,
		kind = "display",
		FontFace = PF.DisplayMedium,
		TextTransparency = 0.15,
		TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.fromScale(1, 1),
		Parent = modeAnchor("ModeSubtitle", SUBTITLE_BOTTOM, SUBTITLE_HEIGHT),
	})
	Locale.apply(subtitle, "COMBAT DE SURF")
	StatsCard.build(modeAnchor("StatsRow", STATS_BOTTOM, StatsCard.Height), MODE_WIDTH)
	local launchRow = modeAnchor("Launch", LAUNCH_BOTTOM, LAUNCH_HEIGHT)
	local launch = UIKit.frame({
		Name = "Button",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(2 * LAUNCH_PAD, LAUNCH_HEIGHT),
		Parent = launchRow,
	})
	-- Ombre décalée de la maquette (9 px 9 px d'encre), sous le bouton
	UIKit.slant({
		Name = "Shadow",
		Color = PC.Ink,
		Position = UDim2.fromOffset(LAUNCH_SHADOW, LAUNCH_SHADOW),
		Size = UDim2.new(1, 0, 0, LAUNCH_HEIGHT),
		Parent = launch,
	})
	local body
	body, launchFill = UIKit.slant({
		Name = "Body",
		Color = PC.Signal,
		Size = UDim2.new(1, 0, 0, LAUNCH_HEIGHT),
		ZIndex = 2,
		Parent = launch,
	})
	launchLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = LAUNCH_CSS,
		kind = "display",
		TextColor3 = PC.Ink,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, LAUNCH_HEIGHT),
		ZIndex = 3,
		Parent = body,
	})
	Locale.apply(launchLabel, "LANCER")
	hintLabel = UIKit.podiumText({
		Name = "Hint",
		Text = "",
		css = HINT_CSS,
		FontFace = PF.BodyBold,
		TextTransparency = 0.15,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(MODE_WIDTH / 2, LAUNCH_HEIGHT),
		Parent = launchRow,
	})
	UIKit.fitWidth(launch, launchLabel, 2 * LAUNCH_PAD, function(width: number)
		local total = width + 2 * LAUNCH_PAD
		hintLabel.Position = UDim2.new(1, -(total + HINT_GAP), 0.5, 0)
		hintLabel.Size = UDim2.fromOffset(MODE_WIDTH - total - HINT_GAP, LAUNCH_HEIGHT)
	end)
	local hit = UIKit.create("TextButton", {
		Name = "Hit",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 4,
		Parent = body,
	})
	hit.MouseEnter:Connect(function()
		if launchEnabled then
			launchFill.BackgroundColor3 = PC.SignalHover
		end
	end)
	hit.MouseLeave:Connect(function()
		launchFill.BackgroundColor3 = if launchEnabled then PC.Signal else PC.Card2
	end)
	hit.Activated:Connect(function()
		if launching or PartyClient.launchState() ~= "launch" then
			return
		end
		-- Entrée dans la manche d'abord : le serveur ne tire les membres du lobby que si le lanceur y entre vraiment
		if callbacks.onLaunch() then
			LobbyScreen.lock()
			PartyClient.launch()
		end
	end)
end

-- Cette méthode permet de construire l'écran (son ScreenGui sous la barre du menu) lorsque le client démarre :
-- `onLaunch` (LANCER, entrée dans la manche), `onNotice` (message sous la barre), `onInventory` (MODIFIER), `reward`
-- (solde de la barre pendant une récompense de mission).
function LobbyScreen.init(handlers: Handlers)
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
	root = UIKit.podiumRoot(gui)
	UIKit.frame({
		Name = "Ink",
		BackgroundColor3 = PC.Ink,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 0,
		Parent = root,
	})
	UIKit.podiumSlab(root, P.Slab.Home).setWord(SLAB_WORD)
	buildLoadout()
	buildMode()
	buildColumn()

	PartyClient.onChanged(paint)
	-- Cette méthode permet de recalculer le statut « sur ce serveur » des amis lorsqu'un joueur arrive ou part pendant
	-- que le lobby est ouvert, sur la dernière liste lue (sans rappeler Roblox).
	local function onPlayersChanged()
		if open and friends then
			friends = applyDebug(FriendsProvider.remerge() or friends) or friends
			paint()
		end
	end
	Players.PlayerAdded:Connect(onPlayersChanged)
	Players.PlayerRemoving:Connect(function()
		-- Après les autres abonnés : le joueur qui part est alors marqué comme partant (FriendsProvider)
		task.defer(onPlayersChanged)
	end)
	for _, attribute in { FriendRules.DEBUG_ATTRIBUTE, DEBUG_ATTRIBUTE } do
		Players.LocalPlayer:GetAttributeChangedSignal(attribute):Connect(function()
			if open then
				refreshFriends()
			end
		end)
	end
	-- Invitation réellement envoyée : destinataires du prompt de Roblox à sa fermeture (vide s'il est annulé)
	pcall(function()
		(SocialService :: any).GameInvitePromptClosed:Connect(function(_sender: Instance, recipientIds: { number })
			local ids: { any } = if type(recipientIds) == "table" then recipientIds else {}
			for _, id in ids do
				if type(id) == "number" then
					noteInvite(id)
				end
			end
			paint()
		end)
	end)
	LocalInventory.onChanged(function()
		if open then
			paintLoadout()
		end
	end)
	Locale.onChanged(function()
		friendsKey = nil
		groupKey = nil
		paint()
	end)
	task.spawn(function()
		while true do
			task.wait(COUNTDOWN_PERIOD)
			if open then
				paintCountdown()
			end
		end
	end)
end

-- Cette méthode permet d'ouvrir le lobby lorsque le menu arrive sur sa page d'accueil ou que le joueur clique JOUER : le
-- serveur le note dans le lobby (ses amis le voient, l'hôte le fait entrer), la liste d'amis est rechargée si elle date.
function LobbyScreen.show()
	if not gui then
		return
	end
	open = true
	launching = false
	-- Lignes refaites à l'ouverture : un survol resté allumé à la fermeture disparaît
	friendsKey = nil
	groupKey = nil
	PartyClient.open()
	gui.Enabled = true
	paint()
	missions.setActive(true)
	paintCountdown()
	if os.clock() - friendsAt >= REFRESH_AFTER then
		refreshFriends()
	end
end

-- Cette méthode permet de fermer le lobby lorsque le joueur va sur une autre page du menu ; `silent` lorsque c'est
-- l'entrée dans la manche (LANCER, enchaînement) : le serveur sait déjà qu'il est en partie.
function LobbyScreen.hide(silent: boolean?)
	if not gui or not open then
		return
	end
	open = false
	gui.Enabled = false
	missions.setActive(false)
	if not silent then
		PartyClient.close()
	end
end

-- Cette méthode permet de bloquer les actions du lobby lorsque le joueur entre dans la manche (LANCER, ou LANCER de
-- l'hôte reçu) : les volets mettent un instant à couvrir l'écran ; levé à la prochaine ouverture.
function LobbyScreen.lock()
	launching = true
	launchEnabled = false
	if launchFill then
		launchFill.BackgroundColor3 = PC.Card2
		launchLabel.TextColor3 = PC.Text3
	end
end

-- Cette méthode permet de savoir si le lobby est ouvert lorsque l'hôte lance (seul un joueur du lobby entre dans la
-- manche avec lui).
function LobbyScreen.isOpen(): boolean
	return open
end

return LobbyScreen
