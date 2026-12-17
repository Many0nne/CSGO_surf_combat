-- Règles pures de Jouer (#772, étape 3 ; docs/ui/refonte/SPEC.md section 7, sources/Lobby.dc.html) : page d'arrivée du
-- menu, titre et phrase selon l'état du groupe, libellé de chaque membre, onglets des amis, membres montrés en 3D,
-- noms coupés, capitales des titres. Sans Instance (modules requis : FriendRules, PartyRules). Testées sous Lune
-- (tests/specs/LobbyScreenRules.spec.luau).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local FriendRules = require(Shared:WaitForChild("FriendRules"))
local PartyRules = require(Shared:WaitForChild("PartyRules"))

local LobbyScreenRules = {}

-- Longueur au plus d'un nom de joueur Roblox (nom d'utilisateur ou nom affiché)
LobbyScreenRules.NAME_MAX = 20
-- Durée (s) d'un message ponctuel à la place de la phrase sous le titre (SPEC section 5)
LobbyScreenRules.NOTICE_TIME = 4
-- Points de suspension d'un nom coupé
LobbyScreenRules.ELLIPSIS = "…"

export type Page = "home" | "lobby"
-- Membre du groupe tel que le lobby le lit (PartyClient.Member)
export type Member = { id: number, name: string, isHost: boolean, isLocal: boolean, presence: PartyRules.Presence }
-- Titre et phrase (gabarits français, `{name}` et `{n}` dans `args`)
export type Heading = { title: string, hint: string, args: { [string]: any }? }

-- Cette méthode permet de choisir la page sur laquelle le menu s'ouvre, au lancement et au retour d'une partie (SPEC
-- section 1, point 2) : Jouer, sauf sur un serveur d'entraînement, où JOUER lance directement (pas de lobby).
function LobbyScreenRules.arrivalPage(training: boolean): Page
	return if training then "home" else "lobby"
end

-- Cette méthode permet d'écrire le titre et la phrase de Jouer lorsque le groupe change (tableau de la SPEC section 7) :
-- seul, hôte à deux ou plus, invité dont l'hôte est dans le lobby, en partie ou au menu. `hostName` nil (hôte qui part) :
-- gabarits « Ton hôte » sans nom.
function LobbyScreenRules.heading(
	count: number,
	isHost: boolean,
	state: PartyRules.LaunchState,
	hostPresence: PartyRules.Presence?,
	hostName: string?
): Heading
	if count <= 1 then
		return { title = "Prêt en solo", hint = "Lance seul ou invite tes amis" }
	end
	if isHost then
		if count == 2 then
			return { title = "Prêts à deux", hint = "Lancer fait entrer tout le groupe" }
		end
		return { title = "Prêts à {n}", hint = "Lancer fait entrer tout le groupe", args = { n = count } }
	end
	local args = if hostName then { name = hostName } else nil
	if state == "waitHost" then
		return {
			title = "En attente",
			hint = if args
				then "{name} est l'hôte, la partie démarre quand il lance"
				else "La partie démarre quand ton hôte lance",
			args = args,
		}
	end
	if hostPresence == "game" then
		return {
			title = if args then "{name} est en partie" else "Ton hôte est en partie",
			hint = "Lance pour le rejoindre",
			args = args,
		}
	end
	return {
		title = if args then "{name} est au menu" else "Ton hôte est au menu",
		hint = "Tu peux lancer seul",
		args = args,
	}
end

local PRESENCE_LABELS: { [PartyRules.Presence]: string } = {
	lobby = "Dans le lobby",
	game = "En partie",
	menu = "Au menu",
}

-- Cette méthode permet de donner la ligne sous le nom d'un membre du groupe lorsque la colonne se dessine : « Toi,
-- hôte » (toi, hôte d'un groupe), « Toi », « Hôte », sinon sa présence (dans le lobby, en partie, au menu).
function LobbyScreenRules.memberLabel(member: Member, count: number): string
	if member.isLocal then
		return if member.isHost and count > 1 then "Toi, hôte" else "Toi"
	end
	if member.isHost then
		return "Hôte"
	end
	return PRESENCE_LABELS[member.presence] or "Au menu"
end

-- Cette méthode permet de séparer les amis en deux onglets lorsque la liste se dessine : en ligne (sur ce serveur, en
-- partie, en ligne) et hors ligne, dans l'ordre de FriendRules.merge ; un ami déjà dans le groupe n'apparaît pas.
function LobbyScreenRules.friendTabs(
	friends: { FriendRules.Friend },
	partyIds: { [number]: boolean }
): ({ FriendRules.Friend }, { FriendRules.Friend })
	local online, offline = {}, {}
	for _, friend in friends do
		if not partyIds[friend.id] then
			table.insert(if friend.status == "offline" then offline else online, friend)
		end
	end
	return online, offline
end

-- Cette méthode permet de lister les membres du groupe montrés en 3D derrière ton personnage lorsque le groupe change :
-- les autres membres présents dans le lobby, dans l'ordre du groupe (hôte d'abord), au plus `max`.
function LobbyScreenRules.shownMembers(members: { Member }, max: number): { Member }
	local shown = {}
	for _, member in members do
		if #shown >= max then
			break
		end
		if not member.isLocal and member.presence == "lobby" then
			table.insert(shown, member)
		end
	end
	return shown
end

-- Arrêt d'un dégradé de Jouer : à `at` px du début du cadre, opacité du voile `opacity` (0 à 1)
export type ShadeStop = { at: number, opacity: number }

-- Cette méthode permet de convertir les arrêts d'un dégradé (px le long d'un cadre de `length` px) en points de
-- transparence (temps de 0 à 1, transparence) lorsque Jouer cale ses dégradés sur la fenêtre : un seul cadre va du bord
-- de l'écran au bout du dégradé, sans jointure. Arrêts hors du cadre écartés, temps strictement croissants, premier à 0
-- et dernier à 1 (exigences de NumberSequence).
function LobbyScreenRules.shadePoints(stops: { ShadeStop }, length: number): { { number } }
	local points: { { number } } = {}
	if length <= 0 then
		return { { 0, 1 }, { 1, 1 } }
	end
	for _, stop in stops do
		local t = math.clamp(stop.at / length, 0, 1)
		local last = points[#points]
		if not last or t > last[1] then
			table.insert(points, { t, 1 - stop.opacity })
		end
	end
	if #points == 0 then
		return { { 0, 1 }, { 1, 1 } }
	end
	points[1][1] = 0
	if points[#points][1] < 1 then
		table.insert(points, { 1, points[#points][2] })
	end
	return points
end

-- Cette méthode permet de découper un texte UTF-8 en caractères lorsqu'un nom est coupé ou mis en capitales.
local function characters(text: string): { string }
	local list = {}
	for _, code in utf8.codes(text) do
		table.insert(list, utf8.char(code))
	end
	return list
end

-- Cette méthode permet de couper un nom à `max` caractères au plus, points de suspension compris, lorsqu'il ne tient pas
-- dans un titre ou une phrase (noms de 20 caractères, SPEC section 11).
function LobbyScreenRules.shortName(name: string, max: number): string
	local chars = characters(name)
	if #chars <= max then
		return name
	end
	return table.concat(chars, "", 1, math.max(1, max - 1)) .. LobbyScreenRules.ELLIPSIS
end

-- Cette méthode permet de donner la capitale d'un caractère (point de code) lorsqu'un titre est mis en capitales :
-- ASCII, minuscules accentuées de Latin-1 (à à þ, sauf ÷) et œ ; string.upper ne touche qu'à l'ASCII.
local function upperCode(code: number): number
	if code >= 97 and code <= 122 then
		return code - 32
	elseif code >= 0xE0 and code <= 0xFE and code ~= 0xF7 then
		return code - 32
	elseif code == 0x153 then
		return 0x152
	end
	return code
end

-- Cette méthode permet de mettre un titre en capitales (« Prêts à deux » → « PRÊTS À DEUX ») lorsqu'il s'affiche :
-- capitales des titres (SPEC section 2), comme le text-transform de la maquette.
function LobbyScreenRules.upper(text: string): string
	local out = {}
	for _, code in utf8.codes(text) do
		table.insert(out, utf8.char(upperCode(code)))
	end
	return table.concat(out)
end

-- Cette méthode permet de donner le message d'une action impossible sur une carte d'ami (au clic, à la place de la
-- phrase, SPEC section 5) : `reason` de FriendRules.action (studio, refused, full).
function LobbyScreenRules.reasonText(action: FriendRules.Action, reason: string): string?
	if reason == "studio" then
		return if action == "follow"
			then "Impossible de rejoindre un autre serveur dans Studio"
			else "Invitation impossible dans Studio"
	end
	return FriendRules.REASONS[reason]
end

return LobbyScreenRules
