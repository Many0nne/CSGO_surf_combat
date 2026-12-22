-- Règles pures du lobby de la charte « Podium » (LobbyScreen, maquette E-Accueil, docs/ui.md « Lobby ») : places du
-- groupe (membres, amis invités en attente, places libres), invitations en attente, ligne près de LANCER, style d'une
-- ligne d'ami et ligne du loadout. Sans Instance ni service ; testées dans tests/specs/LobbyRules.spec.luau. La logique
-- du groupe reste dans PartyRules et celle des amis dans FriendRules : ces règles ne font que l'habiller.
local LobbyRules = {}

-- Places par rangée au plus (maquette : 6), capacité jusqu'à laquelle toutes les places du serveur sont montrées (sur
-- deux rangées au plus), et durée (s) pendant laquelle un ami invité reste « en attente » sans arriver
LobbyRules.SLOTS_PER_ROW = 6
LobbyRules.ALL_SLOTS_UP_TO = 2 * LobbyRules.SLOTS_PER_ROW
LobbyRules.PENDING_TIME = 300

-- Cette méthode permet de donner le nombre de places par rangée lorsque le groupe se dessine : toutes sur une rangée
-- jusqu'à 6, en deux rangées égales jusqu'à 12 (8 joueurs par serveur : 2 x 4), 6 au-delà.
function LobbyRules.slotColumns(capacity: number): number
	if capacity <= LobbyRules.SLOTS_PER_ROW then
		return math.max(capacity, 1)
	elseif capacity <= LobbyRules.ALL_SLOTS_UP_TO then
		return math.ceil(capacity / 2)
	end
	return LobbyRules.SLOTS_PER_ROW
end

export type Member = { id: number, name: string, isHost: boolean, isLocal: boolean, presence: string }
export type Pending = { id: number, name: string }
export type Slot = {
	kind: "member" | "pending" | "free",
	id: number?,
	name: string?,
	isHost: boolean?,
	isLocal: boolean?,
	presence: string?,
}
-- Style d'une ligne d'ami : filet et statut (`success` en ligne, `offline`, `party` dans le groupe), bouton (`primary`
-- jaune, `ghost` contour, `sent` invitation envoyée, `disabled`, nil sans action) et son texte
export type FriendStyle = { tone: "success" | "offline" | "party", button: string?, buttonText: string? }

-- Cette méthode permet de donner le nombre de places affichées lorsque le groupe se dessine : toutes celles du serveur
-- jusqu'à 12 (le groupe n'a pas d'autre limite que le serveur) ; au-delà, au moins une rangée complète, une place libre
-- de plus tant que le serveur en a, arrondi à la rangée. Jamais moins que les occupants.
function LobbyRules.slotCount(occupied: number, capacity: number): number
	if capacity <= LobbyRules.ALL_SLOTS_UP_TO then
		return math.max(occupied, capacity)
	end
	local perRow = LobbyRules.SLOTS_PER_ROW
	local wanted = if occupied < capacity then occupied + 1 else occupied
	local rounded = math.max(perRow, math.ceil(wanted / perRow) * perRow)
	return math.max(occupied, math.min(rounded, capacity))
end

-- Cette méthode permet de lister les places du groupe lorsque le lobby se dessine : les membres (hôte en premier, ordre
-- reçu), puis les amis invités qui ne sont pas encore arrivés (dans la limite du serveur), puis des places libres.
function LobbyRules.slots(members: { Member }, pending: { Pending }, capacity: number): { Slot }
	local list: { Slot } = {}
	local inParty: { [number]: boolean } = {}
	for _, member in members do
		inParty[member.id] = true
		table.insert(list, {
			kind = "member",
			id = member.id,
			name = member.name,
			isHost = member.isHost,
			isLocal = member.isLocal,
			presence = member.presence,
		})
	end
	for _, friend in pending do
		if #list >= capacity then
			break
		end
		if not inParty[friend.id] then
			table.insert(list, { kind = "pending", id = friend.id, name = friend.name })
		end
	end
	for _ = #list + 1, LobbyRules.slotCount(#list, capacity) do
		table.insert(list, { kind = "free" })
	end
	return list
end

-- Cette méthode permet de lister les invitations encore en attente lorsque le lobby se dessine : envoyées depuis moins
-- de PENDING_TIME s (`sentAt` : heure d'envoi par id), sans les amis déjà dans le groupe, plus anciennes d'abord.
function LobbyRules.pendingIds(sentAt: { [number]: number }, now: number, partyIds: { [number]: boolean }): { number }
	local ids = {}
	for id, at in sentAt do
		if not partyIds[id] and now - at < LobbyRules.PENDING_TIME then
			table.insert(ids, id)
		end
	end
	table.sort(ids, function(a, b)
		if sentAt[a] ~= sentAt[b] then
			return sentAt[a] < sentAt[b]
		end
		return a < b
	end)
	return ids
end

-- Cette méthode permet d'écrire la ligne à gauche de LANCER lorsque le groupe change : seul, « TU PEUX LANCER SEUL »
-- (maquette), ou « EN ATTENTE DE n AMI(S) » tant que des invitations sont en attente ; à plusieurs, la ligne « qui
-- lance » de PartyRules.statusLine (`status`, `args`). Renvoie le gabarit français et ses paramètres.
function LobbyRules.launchHint(
	count: number,
	pendingCount: number,
	status: string,
	args: { [string]: any }?
): (string, { [string]: any }?)
	if count > 1 then
		return status, args
	end
	if pendingCount == 1 then
		return "EN ATTENTE DE 1 AMI", nil
	elseif pendingCount > 1 then
		return "EN ATTENTE DE {n} AMIS", { n = pendingCount }
	end
	return "TU PEUX LANCER SEUL", nil
end

-- Cette méthode permet de compter les amis en ligne (sur ce serveur, dans le jeu ou ailleurs) lorsque l'en-tête AMIS
-- s'écrit.
function LobbyRules.onlineCount(friends: { { status: string } }): number
	local count = 0
	for _, friend in friends do
		if friend.status ~= "offline" then
			count += 1
		end
	end
	return count
end

-- Cette méthode permet de choisir le style d'une ligne d'ami lorsque la liste se dessine (maquette E-Accueil) : filet
-- vert en ligne, gris hors ligne ; INVITER ou REJOINDRE en jaune pour un ami en ligne, en contour sinon ; « INVITÉ ✓ »
-- une fois l'invitation envoyée ; atténué si l'action est impossible (FriendRules.action) ; rien dans le groupe.
function LobbyRules.friendStyle(
	status: string,
	inParty: boolean,
	action: string?,
	enabled: boolean,
	invited: boolean
): FriendStyle
	local tone: "success" | "offline" | "party" = if inParty
		then "party"
		elseif status == "offline" then "offline"
		else "success"
	if inParty or not action then
		return { tone = tone, button = nil, buttonText = nil }
	end
	local text = if action == "follow" then "REJOINDRE" else "INVITER"
	if not enabled then
		return { tone = tone, button = "disabled", buttonText = text }
	end
	if action == "invite" and invited then
		return { tone = tone, button = "sent", buttonText = "INVITÉ ✓" }
	end
	return { tone = tone, button = if status == "offline" then "ghost" else "primary", buttonText = text }
end

-- Cette méthode permet d'écrire la ligne du loadout (« AWP IREZUMI · KARAMBIT ») lorsque l'équipement change : pour
-- chaque emplacement, le nom de l'arme puis celui du skin (rien pour un d'origine), en capitales.
function LobbyRules.loadoutLine(parts: { { weapon: string, skin: string? } }): string
	local names = {}
	for _, part in parts do
		local text = if part.skin and part.skin ~= "" then part.weapon .. " " .. part.skin else part.weapon
		table.insert(names, string.upper(text))
	end
	return table.concat(names, " · ")
end

return LobbyRules
