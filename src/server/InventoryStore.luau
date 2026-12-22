-- Inventaire des joueurs (#267), décidé par le serveur : items possédés = inventaire par défaut (M9, AWP) + items
-- sauvegardés (DataStore `PlayerInventory_v1`) + tout le catalogue pour un admin (`Roles`, #266). Règles pures dans
-- `InventoryRules`. Le serveur ne place dans le sac que les Tools possédés, copiés de `ReplicatedStorage.Tools` (le
-- StarterPack est vide : rien n'est donné d'office), à chaque apparition et à chaque changement d'inventaire ; un Tool
-- non possédé qui arrive en main est retiré (`init.server`, `trackWeapon3P`) et le Validator refuse ses tirs et coups.
-- Lecture DataStore en échec (ou données d'une version plus récente) : inventaire par défaut (et admin), sauvegarde
-- coupée pour la session. Écriture par UpdateAsync qui réunit les ids déjà enregistrés et ceux de la session (un
-- inventaire ne fait que grandir) : une sauvegarde en retard ou d'un autre serveur n'efface rien.
-- Équipement (#280) : une arme par emplacement (SNIPER, COUTEAU) et son skin, choisis à l'accueil (remote `EquipItem`,
-- refusé en partie) et enregistrés dans le même DataStore (`equipped`) ; seules les armes équipées vont dans le sac.
-- Le choix est résolu contre les items possédés : un item qui ne l'est plus laisse la place à l'équipement par défaut.
-- Studio seulement : attribut Player `DebugInventory` = "default" (posé en contexte serveur), le joueur est traité
-- comme un non-admin, pour vérifier l'inventaire par défaut avec le compte propriétaire.
-- Monnaies (#396, dollars et gemmes depuis #736) : le portefeuille (`wallet`, WalletRules) est dans le même
-- enregistrement. Les gains en dollars de la session partent en lots numérotés avec chaque écriture (`addDollars`) ; un
-- débit, un achat ou un reçu de gemmes passe par `transact`, une UpdateAsync immédiate qui applique une opération pure à
-- l'enregistrement stocké et rend son résultat après l'écriture. Les écritures d'un joueur (sauvegarde ou transaction)
-- passent une à la fois, dans l'ordre d'arrivée. Façade : WalletStore. Contrat de `transact` : docs/architecture.md
-- (« Monnaies »).
-- Niveau de compte (#728) : la progression (`progress`, LevelRules) suit le même chemin que le portefeuille : relue au
-- chargement, changée seulement par une transaction (LevelService), adoptée après chaque écriture et publiée dans les
-- attributs informatifs `AccountXp`, `AccountLevel`, `TierCratesBasic` et `TierCratesPremium`.
-- Missions du jour (#731) : l'avancée (`addMissions`, MissionService) part dans les mêmes lots que les dollars, une
-- récompense par une transaction ; attribut informatif `Missions` (MissionRules.encode), avancée en attente comprise.
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterPack = game:GetService("StarterPack")

local InventoryRules = require(ReplicatedStorage.Shared.InventoryRules)
local FragmentRules = require(ReplicatedStorage.Shared.FragmentRules)
local LevelRules = require(ReplicatedStorage.Shared.LevelRules)
local MissionRules = require(ReplicatedStorage.Shared.MissionRules)
local TutorialRules = require(ReplicatedStorage.Shared.TutorialRules)
local WalletRules = require(ReplicatedStorage.Shared.WalletRules)
local CheatLog = require(ServerScriptService.Server.CheatLog)
local Participants = require(ServerScriptService.Server.Participants)
local Roles = require(ServerScriptService.Server.Roles)

local DEBUG_ATTRIBUTE = "DebugInventory"
local BACKPACK_WAIT = 5 -- s d'attente maximale du sac d'un personnage qui vient d'apparaître
local CLOSE_WAIT = 25 -- s d'attente maximale des sauvegardes en vol à l'arrêt du serveur (budget Roblox : 30 s)
local SAVE_RETRY_DELAY = 60 -- s avant un nouvel essai d'une sauvegarde en échec (panne passagère du DataStore)
-- Échecs d'affilée (de 3 essais chacun) après lesquels une sauvegarde en échec n'est plus retentée que toutes les
-- FAILED_SAVE_INTERVAL s, sans fin tant que le joueur est là (#408) ; un joueur parti est abandonné après autant
-- d'échecs depuis son départ (une écriture très en retard écraserait l'équipement choisi depuis sur un autre serveur)
local MAX_SAVE_FAILURES = 5
-- s entre deux essais d'une sauvegarde après MAX_SAVE_FAILURES échecs (rythme d'une auto-sauvegarde, comme StatsStore)
local FAILED_SAVE_INTERVAL = 120
-- s entre deux écritures en échec d'un même profil à l'arrêt du serveur (#408), tant que closeDeadline le permet : une
-- écriture par clé toutes les 6 s chez Roblox, au-delà elles s'accumulent dans sa file
local CLOSE_RETRY_DELAY = 6
-- s d'attente en plus de CLOSE_WAIT pour une écriture lancée avant closeDeadline et encore en vol (budget : 30 s)
local CLOSE_IN_FLIGHT_GRACE = 4
-- s minimum entre deux écritures d'un même profil après un changement d'équipement : Roblox limite les écritures d'une
-- clé (une toutes les 6 s), des clics rapprochés sont réunis en une seule écriture
local EQUIP_SAVE_SPACING = 6
-- s entre un gain en dollars et son écriture (#396) : les gains rapprochés (une manche) partent ensemble. Une
-- transaction ou un don écrivent tout de suite, sans attendre cet espacement (Roblox met alors l'écriture en file)
local GAINS_SAVE_DELAY = 6

-- owned : items possédés, recalculés à chaque changement (setup, chargement, déblocage, debug) et lus à chaque tir.
-- equipped : choix relu puis modifié (#280, nil tant que rien n'est choisi ni relu) ; chosen : emplacements choisis dans
-- cette session, seuls écrits (un autre serveur garde les siens) ; resolved : équipement appliqué, recalculé avec owned.
-- Portefeuille (#396) : wallet, dernier état stocké connu ; session/seq, id de cette session et dernier numéro de lot
-- donné ; batches, lots de gains envoyés et pas encore confirmés (renvoyés tels quels) ; gains, dollars gagnés depuis
-- le dernier lot ; sessionOnly, solde de session de Studio (DebugDollars sans accès aux API), jamais écrit ; loadFailed, la
-- lecture DataStore a échoué (seul cas où ce solde de session est permis).
-- progress : dernière progression stockée connue (#728), comme `wallet`. missions : dernières missions stockées connues
-- (#731) ; missionGains : leur avancée depuis le dernier lot.
-- saving : une écriture du profil est en cours ; waiters : transactions en attente de leur tour (FIFO).
type Profile = {
	stored: { string },
	owned: InventoryRules.Owned,
	equipped: InventoryRules.Equipped?,
	chosen: InventoryRules.Equipped,
	resolved: InventoryRules.Equipped,
	loaded: boolean,
	dirty: boolean,
	saving: boolean,
	waiters: { thread },
	lastSaveAt: number,
	canSave: boolean,
	failures: number,
	wallet: WalletRules.Wallet,
	session: string,
	seq: number,
	batches: { WalletRules.Batch },
	gains: number,
	sessionOnly: boolean,
	loadFailed: boolean,
	progress: LevelRules.Progress,
	missions: MissionRules.Missions,
	missionGains: MissionRules.Delta?,
}

-- Issue d'une transaction : écrite (`ok`, opération appliquée ou déjà appliquée par un essai signalé en échec), refusée
-- par l'opération selon l'état stocké (`rejected`, rien d'écrit), inventaire pas chargé ou pas sauvegardable
-- (`loading`), écriture en échec (`failed`, rien d'appliqué)
export type TransactStatus = "ok" | "rejected" | "loading" | "failed"

local store: DataStore? = nil
local profiles: { [Player]: Profile } = {}
-- Sauvegardes en cours, attendues par BindToClose (celles lancées au départ d'un joueur comprises)
local savesInFlight = 0
-- Sauvegardes programmées plus tard (espacement, nouvel essai), lancées tout de suite par BindToClose : le joueur peut
-- être déjà parti (plus dans `profiles`)
local pendingSaves: { [Profile]: { player: Player, due: number } } = {}
-- Chargement d'un personnage en vol (SpawnManager.isSpawning), branché par init
local spawningCheck: (Player) -> boolean = function(_player: Player)
	return false
end
-- Arrêt du serveur en cours (BindToClose) : une sauvegarde en échec est retentée CLOSE_RETRY_DELAY s plus tard, et
-- aucun essai ne part s'il ne peut pas finir avant closeDeadline (math.huge hors arrêt)
local closing = false
local closeDeadline = math.huge
-- Inventaire des bots (#267) : celui par défaut, jamais sauvegardé
local BOT_OWNED = InventoryRules.resolve(nil, false)

local InventoryStore = {}

-- Cette méthode permet d'ouvrir le DataStore une seule fois lorsque le premier joueur arrive ; nil si les services
-- d'API sont coupés (Studio sans « Enable Studio Access to API Services »).
local function getStore(): DataStore?
	if store then
		return store
	end
	local ok, result = pcall(DataStoreService.GetDataStore, DataStoreService, "PlayerInventory_v1")
	if ok then
		store = result
	end
	return store
end

-- Cette méthode permet de savoir si une attente ou un essai de `duration` s finit avant la fin du budget de l'arrêt
-- (closeDeadline) lorsqu'il va commencer ; toujours vrai hors arrêt.
local function hasTimeFor(duration: number): boolean
	return os.clock() + duration < closeDeadline
end

-- Cette méthode permet de lire ou d'écrire le DataStore avec trois essais espacés lorsque le réseau ou les quotas
-- refusent une requête (aucun essai à l'arrêt après closeDeadline) ; renvoie la réussite et le résultat.
local function withRetry(fn: () -> any): (boolean, any)
	if not hasTimeFor(0) then
		return false, nil
	end
	for attempt = 1, 3 do
		local startedAt = os.clock()
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		local pause = 2 ^ attempt
		-- Un nouvel essai ne part que si l'attente et un essai aussi long que celui-ci tiennent avant closeDeadline
		if attempt == 3 or not hasTimeFor(pause + os.clock() - startedAt) then
			break
		end
		task.wait(pause)
	end
	return false, nil
end

-- Cette méthode permet de savoir si un joueur compte comme admin pour l'inventaire lorsqu'il est calculé : rôle Admin,
-- sauf en Studio sous `DebugInventory` = "default" (simulation d'un non-admin).
local function isAdmin(player: Player): boolean
	if RunService:IsStudio() and player:GetAttribute(DEBUG_ATTRIBUTE) == "default" then
		return false
	end
	return Roles.hasRole(player, Roles.ADMIN)
end

-- Cette méthode permet de lire les items possédés d'un joueur lorsqu'un système serveur en a besoin ; joueur inconnu
-- (parti, pas encore inscrit) : l'inventaire par défaut (et tout pour un admin).
function InventoryStore.owned(player: Player): InventoryRules.Owned
	local profile = profiles[player]
	return if profile then profile.owned else InventoryRules.resolve(nil, isAdmin(player))
end

-- Cette méthode permet de savoir si un participant possède un Tool lorsque le serveur valide un equip, un tir ou un
-- coup (Validator) : inventaire du joueur, inventaire par défaut pour un bot.
function InventoryStore.ownsTool(participant: Participants.Participant, toolName: string): boolean
	local player = participant.player
	local owned = if participant.isBot or not player then BOT_OWNED else InventoryStore.owned(player)
	return InventoryRules.ownsTool(owned, toolName)
end

-- Cette méthode permet de lire l'équipement appliqué d'un joueur (#280) lorsqu'un système serveur en a besoin ; joueur
-- inconnu : l'équipement par défaut.
function InventoryStore.equipped(player: Player): InventoryRules.Equipped
	local profile = profiles[player]
	return if profile then profile.resolved else InventoryRules.resolveEquipped(nil, InventoryStore.owned(player))
end

-- Cette méthode permet de lister les Tools du joueur (sac et main) lorsqu'ils sont comparés à son inventaire.
local function presentTools(player: Player): { Tool }
	local tools: { Tool } = {}
	for _, container in { player:FindFirstChildOfClass("Backpack"), player.Character } do
		if container then
			for _, child in container:GetChildren() do
				if child:IsA("Tool") then
					table.insert(tools, child)
				end
			end
		end
	end
	return tools
end

-- Cette méthode permet de mettre le sac d'un joueur en accord avec son équipement lorsqu'il apparaît, qu'un nouveau sac
-- lui est donné ou que son inventaire change : Tools des armes équipées (#280) copiés de ReplicatedStorage.Tools, les
-- autres retirés (main comprise). Idempotente : sans effet si le sac est déjà juste.
function InventoryStore.syncTools(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildWhichIsA("Humanoid")
	if not (character and humanoid and humanoid.Health > 0) then
		return -- au menu ou mort (corps encore en place) : le sac sera rempli à l'apparition
	end
	local backpack = player:FindFirstChildOfClass("Backpack") or player:WaitForChild("Backpack", BACKPACK_WAIT)
	if not (backpack and backpack:IsA("Backpack")) or player.Character ~= character then
		return
	end
	local tools = presentTools(player)
	local names = {}
	for _, tool in tools do
		table.insert(names, tool.Name)
	end
	-- Tutoriel (#702) : sans armes, sac vidé (le nouveau sac de son personnage déclenche aussi cette synchronisation)
	local inTutorial = character:GetAttribute(TutorialRules.ATTRIBUTE) == true
	local wanted = if inTutorial then {} else InventoryRules.equippedTools(InventoryStore.equipped(player))
	local give, remove = InventoryRules.toolChanges(wanted, names)
	for _, tool in tools do
		if table.find(remove, tool.Name) then
			tool:Destroy()
		end
	end
	local folder = ReplicatedStorage:FindFirstChild("Tools")
	for _, name in give do
		local source = folder and folder:FindFirstChild(name)
		if source and source:IsA("Tool") then
			source:Clone().Parent = backpack
		else
			warn("[InventoryStore] Tool " .. name .. " introuvable dans ReplicatedStorage.Tools")
		end
	end
end

-- Cette méthode permet de recalculer et publier l'inventaire et l'équipement d'un joueur (attributs informatifs
-- `OwnedItems` et `EquippedItems`, lus par l'accueil et les Réglages du client) et de remettre son sac en accord
-- lorsqu'ils changent (chargement, déblocage, équipement, debug Studio).
local function refresh(player: Player, profile: Profile)
	profile.owned = InventoryRules.resolve(profile.stored, isAdmin(player))
	profile.resolved = InventoryRules.resolveEquipped(profile.equipped, profile.owned)
	if not player.Parent then
		return
	end
	player:SetAttribute(InventoryRules.ATTRIBUTE, InventoryRules.encode(profile.owned))
	player:SetAttribute(InventoryRules.EQUIPPED_ATTRIBUTE, InventoryRules.encodeEquipped(profile.resolved))
	task.spawn(InventoryStore.syncTools, player)
end

-- Cette méthode permet de savoir si le solde d'un profil est connu et peut changer : inventaire chargé et
-- sauvegardable, ou solde de session de Studio.
local function walletReady(profile: Profile?): boolean
	return profile ~= nil and profile.loaded and (profile.canSave or profile.sessionOnly)
end

-- Cette méthode permet de calculer les dollars pas encore confirmés d'un profil (lots envoyés, gains en attente)
-- lorsque le solde est lu ou qu'une sauvegarde coupée les signale perdus.
local function pendingGains(profile: Profile): number
	local pending = profile.gains
	for _, batch in profile.batches do
		pending += batch.dollars
	end
	return pending
end

-- Cette méthode permet de calculer le solde d'une monnaie d'un profil (stocké connu, plus, pour les dollars, les lots pas
-- encore confirmés et les gains pas encore mis en lot) lorsqu'un système serveur ou un attribut du Player le lit.
local function walletBalance(profile: Profile, currency: WalletRules.Currency): number
	local stored = WalletRules.balance(profile.wallet, currency)
	if currency == WalletRules.GEMS then
		return stored
	end
	return WalletRules.clamp(stored + pendingGains(profile))
end

-- Cette méthode permet de calculer les missions d'un profil (stockées connues, plus l'avancée pas encore confirmée) et le
-- dernier jour de « Se connecter » récupéré lorsqu'elles sont publiées ou lues.
local function missionState(profile: Profile): (MissionRules.Missions, number)
	local missions, rewardDay = MissionRules.read(profile.missions), profile.wallet.rewardDay
	for _, batch in profile.batches do
		if batch.missions then
			missions, rewardDay = MissionRules.apply(missions, rewardDay, batch.missions)
		end
	end
	if profile.missionGains then
		missions, rewardDay = MissionRules.apply(missions, rewardDay, profile.missionGains)
	end
	return missions, rewardDay
end

-- Cette méthode permet de poser les attributs informatifs `Dollars`, `Gems` (#736) et `Missions` (#731, absent si elles
-- sont coupées) lorsque les soldes ou les missions changent ou sont relus ; rien tant qu'ils ne sont pas connus, pour que le
-- menu affiche « — » plutôt qu'un 0 trompeur.
local function publishWallet(player: Player, profile: Profile)
	if walletReady(profile) and profiles[player] == profile and player.Parent then
		player:SetAttribute(WalletRules.ATTRIBUTE, walletBalance(profile, WalletRules.DOLLARS))
		player:SetAttribute(WalletRules.GEMS_ATTRIBUTE, walletBalance(profile, WalletRules.GEMS))
		player:SetAttribute(
			MissionRules.ATTRIBUTE,
			if MissionRules.enabled() then MissionRules.encode(missionState(profile)) else nil
		)
		-- Niveau de compte (#728) : XP totale, niveau (classement Tab des autres joueurs), caisses de palier à ouvrir
		local progress = profile.progress
		player:SetAttribute(LevelRules.XP_ATTRIBUTE, progress.xp)
		player:SetAttribute(FragmentRules.ATTRIBUTE, progress.fragments.count)
		player:SetAttribute(LevelRules.LEVEL_ATTRIBUTE, (LevelRules.levelOf(progress.xp)))
		for _, kind in LevelRules.KINDS do
			player:SetAttribute(LevelRules.CRATE_ATTRIBUTES[kind], progress.crates[kind])
		end
	end
end

-- Cette méthode permet d'adopter le portefeuille stocké relu ou écrit lorsqu'une écriture se termine : les lots que
-- sa marque de session couvre y sont déjà, ils ne sont plus à renvoyer. La progression (#728) et les missions (#731) du
-- même enregistrement sont adoptées telles quelles.
local function adoptWallet(profile: Profile, record: any)
	local stored = if type(record) == "table" then record else {}
	profile.progress = LevelRules.read(stored.progress)
	profile.missions = MissionRules.read(stored.missions)
	profile.wallet = WalletRules.read(stored.wallet)
	local applied = WalletRules.appliedSeq(profile.wallet, profile.session)
	local remaining: { WalletRules.Batch } = {}
	for _, batch in profile.batches do
		if batch.seq > applied then
			table.insert(remaining, batch)
		end
	end
	profile.batches = remaining
end

-- Cette méthode permet de mettre les dollars et l'avancée des missions en attente dans un nouveau lot numéroté lorsqu'une
-- écriture part (ou que le jour des missions change).
local function closeBatch(profile: Profile)
	if profile.gains <= 0 and not profile.missionGains then
		return
	end
	profile.seq += 1
	table.insert(
		profile.batches,
		{ seq = profile.seq, dollars = profile.gains, missions = profile.missionGains } :: WalletRules.Batch
	)
	profile.gains = 0
	profile.missionGains = nil
end

-- Cette méthode permet de préparer la part portefeuille d'une écriture lorsqu'elle part : les gains en attente forment
-- un nouveau lot, une transaction reçoit son propre numéro (`upTo`) ; les lots partent tous jusqu'à confirmation.
local function walletChange(profile: Profile, forOperation: boolean): InventoryRules.WalletChange
	closeBatch(profile)
	if forOperation then
		profile.seq += 1
	end
	return { session = profile.session, batches = table.clone(profile.batches), upTo = profile.seq }
end

local saveProfile: (Player, Profile) -> ()

-- Cette méthode permet de choisir le délai avant un nouvel essai d'une sauvegarde en échec (hors arrêt) lorsqu'elle se
-- termine ou qu'un changement arrive pendant la panne ; nil : abandonnée (joueur parti, MAX_SAVE_FAILURES échecs).
local function retryDelay(player: Player, profile: Profile): number?
	if profile.failures < MAX_SAVE_FAILURES then
		return SAVE_RETRY_DELAY
	elseif profiles[player] ~= profile then
		return nil
	end
	return FAILED_SAVE_INTERVAL
end

-- Cette méthode permet de programmer une seule écriture d'un profil (espacée d'EQUIP_SAVE_SPACING, ou après `delay`),
-- l'échéance la plus proche l'emportant, lorsqu'un changement ne peut pas partir tout de suite ; BindToClose l'avance.
-- Pendant une panne (échecs d'affilée), un changement (gain, équipement) n'avance pas le nouvel essai (#408).
local function queueSave(player: Player, profile: Profile, delay: number?)
	local wait = delay or math.max(0, profile.lastSaveAt + EQUIP_SAVE_SPACING - os.clock())
	if profile.failures > 0 and not closing then
		wait = math.max(wait, retryDelay(player, profile) or 0)
	elseif closing and not hasTimeFor(wait) then
		-- Arrêt : un changement (gain de fin de manche) qui partirait après closeDeadline part tout de suite
		wait = 0
	end
	local due = os.clock() + wait
	local current = pendingSaves[profile]
	if current and current.due <= due then
		return
	end
	local entry = { player = player, due = due }
	pendingSaves[profile] = entry
	task.delay(wait, function()
		if pendingSaves[profile] == entry then
			pendingSaves[profile] = nil
			saveProfile(player, profile)
		end
	end)
end

-- Cette méthode permet de prendre le tour d'écriture d'un profil lorsqu'une transaction arrive : tout de suite s'il est
-- libre, sinon après les écritures déjà en cours ou en attente (le tour est passé par `release`).
local function acquire(profile: Profile)
	if profile.saving then
		table.insert(profile.waiters, coroutine.running())
		coroutine.yield()
	else
		profile.saving = true
	end
end

-- Cette méthode permet de signaler l'abandon de la sauvegarde d'un profil lorsqu'elle ne sera plus retentée (arrêt du
-- serveur sans temps restant, joueur parti après trop d'échecs) : inventaire, équipement et gains non écrits.
local function warnAbandoned(player: Player, profile: Profile, reason: string)
	warn(
		"[InventoryStore] sauvegarde abandonnée pour",
		player.Name,
		"(" .. reason .. ") — items et équipement de la session non écrits, gains perdus :",
		pendingGains(profile)
	)
end

-- Cette méthode permet de rendre le tour d'écriture d'un profil lorsqu'une écriture se termine : à la transaction
-- suivante s'il y en a une, sinon ce qui a changé entre-temps est programmé, jamais dans le thread de l'appelant (une
-- transaction rend son issue tout de suite) : échec, plus tard (arrêt : CLOSE_RETRY_DELAY s, s'il reste le temps).
local function release(player: Player, profile: Profile)
	while #profile.waiters > 0 do
		local waiter = table.remove(profile.waiters, 1) :: thread
		-- Une attente annulée (task.cancel) laisse un thread mort : passer au suivant plutôt que bloquer la file
		if coroutine.status(waiter) == "suspended" then
			task.spawn(waiter)
			return
		end
	end
	profile.saving = false
	if not (profile.dirty and profile.canSave) then
		return
	end
	if closing then
		local delay = if profile.failures > 0 then CLOSE_RETRY_DELAY else 0
		if hasTimeFor(delay) then
			queueSave(player, profile, delay)
		else
			warnAbandoned(player, profile, "arrêt du serveur")
		end
	elseif profile.failures == 0 then
		queueSave(player, profile)
	else
		local delay = retryDelay(player, profile)
		if delay then
			-- Une écriture programmée pendant celle qui vient d'échouer (gain, équipement) ne raccourcit pas le délai
			pendingSaves[profile] = nil
			queueSave(player, profile, delay)
		else
			warnAbandoned(player, profile, "joueur parti, " .. profile.failures .. " échecs")
		end
	end
end

-- Cette méthode permet de signaler une écriture en échec lorsqu'elle a épuisé ses essais : le profil reste à écrire
-- (lots de gains compris), retenté ou abandonné par `release` (cf. retryDelay).
local function noteFailure(player: Player, profile: Profile)
	profile.dirty = true
	profile.failures += 1
	warn("[InventoryStore] sauvegarde impossible pour", player.Name, "après", profile.failures, "échec(s)")
end

-- Cette méthode permet de couper la sauvegarde d'un profil lorsqu'une écriture trouve un format stocké que cette
-- version ne sait pas réécrire (serveur plus récent) : solde retiré de l'affichage, gains non écrits signalés.
local function noteRefused(player: Player, profile: Profile)
	profile.canSave = false
	local unsaved = pendingGains(profile)
	warn(
		"[InventoryStore] format enregistré inconnu pour",
		player.Name,
		"— inventaire et monnaies non sauvegardés, dollars perdus :",
		unsaved
	)
	if profiles[player] == profile and player.Parent then
		player:SetAttribute(WalletRules.ATTRIBUTE, nil)
		player:SetAttribute(WalletRules.GEMS_ATTRIBUTE, nil)
		-- Niveau (#728) : plus rien ne s'écrit, la jauge et les caisses de palier disparaissent aussi
		player:SetAttribute(LevelRules.XP_ATTRIBUTE, nil)
		player:SetAttribute(FragmentRules.ATTRIBUTE, nil)
		player:SetAttribute(LevelRules.LEVEL_ATTRIBUTE, nil)
		for _, kind in LevelRules.KINDS do
			player:SetAttribute(LevelRules.CRATE_ATTRIBUTES[kind], nil)
		end
		player:SetAttribute(MissionRules.ATTRIBUTE, nil)
	end
end

-- Cette méthode permet de réunir aux items de la session ceux d'un enregistrement écrit lorsqu'une transaction aboutit,
-- et de republier l'inventaire s'il a grandi (objet acheté, item écrit entre-temps par un autre serveur).
local function adoptItems(player: Player, profile: Profile, raw: any)
	local union = table.clone(profile.stored)
	if type(raw) == "table" then
		table.move(raw, 1, #raw, #union + 1, union)
	end
	local merged = InventoryRules.sanitizeStored(union, math.huge)
	if #merged ~= #profile.stored then
		profile.stored = merged
		refresh(player, profile)
	end
end

-- Cette méthode permet de lire un enregistrement sans le cache du serveur lorsqu'une écriture incertaine est vérifiée ;
-- renvoie la réussite et la valeur.
local function getFresh(ds: DataStore, key: string): (boolean, any)
	local okOptions, options = pcall(function()
		local fresh = Instance.new("DataStoreGetOptions")
		fresh.UseCache = false
		return fresh
	end)
	return pcall(function()
		return ds:GetAsync(key, if okOptions then options else nil)
	end)
end

-- Cette méthode permet d'écrire un profil dont le tour d'écriture est pris : items, équipement choisi, lots de gains et
-- opération `op` éventuelle en une UpdateAsync ; rend l'issue (TransactStatus) et le résultat de `op`.
local function runWrite(
	player: Player,
	profile: Profile,
	ds: DataStore,
	op: InventoryRules.Operation?
): (TransactStatus, any)
	local wasDirty, lastSaveAt = profile.dirty, profile.lastSaveAt
	profile.dirty = false
	-- Au départ de l'écriture : les clics qui arrivent pendant qu'elle part se calent sur EQUIP_SAVE_SPACING
	profile.lastSaveAt = os.clock()
	local stored = profile.stored
	-- Seuls les emplacements choisis dans cette session : ceux relus au chargement ne réécrasent pas un autre serveur
	local chosen = table.clone(profile.chosen)
	local change = walletChange(profile, op ~= nil)
	local status: InventoryRules.MergeStatus = "refused"
	local result: any = nil
	local seen: any = nil
	local opError: any = nil
	local guarded: InventoryRules.Operation? = nil
	if op then
		-- Cette méthode permet d'appeler l'opération lorsque la fusion l'applique : une erreur (bug) devient un refus de
		-- motif "error", pas une panne du DataStore retentée.
		guarded = function(record: InventoryRules.Record): (InventoryRules.Record?, any)
			local okOp, nextRecord, value = pcall(op, record)
			if okOp then
				return nextRecord, value
			end
			opError = nextRecord
			return nil, "error"
		end
	end
	local key = tostring(player.UserId)
	local ok, written = withRetry(function()
		return ds:UpdateAsync(key, function(old)
			local record
			record, status, result = InventoryRules.mergeForSave(old, stored, chosen, change, guarded)
			seen = old
			return record
		end)
	end)
	if not ok and op and hasTimeFor(0) then
		-- Tous les essais signalés en échec : l'un d'eux a pu passer (réponse perdue). La marque de l'opération le dit.
		local readOk, data = getFresh(ds, key)
		local wallet = WalletRules.read(if readOk and type(data) == "table" then data.wallet else nil)
		if readOk and WalletRules.appliedSeq(wallet, profile.session) >= change.upTo then
			ok, written, status, result = true, data, "replayed", nil
		end
	end
	if ok and status == "refused" then
		profile.dirty = profile.dirty or wasDirty
		profile.lastSaveAt = lastSaveAt
		noteRefused(player, profile)
		return "loading", nil
	elseif ok and status == "rejected" then
		-- DataStore joignable : les échecs d'avant ne retardent plus la sauvegarde de ce qui reste (#408)
		profile.failures = 0
		-- Rien d'écrit : l'état stocké relu remplace la copie locale ; ce qui a changé pendant l'attente reste à écrire
		adoptWallet(profile, seen)
		profile.dirty = profile.dirty
			or wasDirty
			or #profile.batches > 0
			or profile.gains > 0
			or profile.missionGains ~= nil
		profile.lastSaveAt = lastSaveAt
		if opError ~= nil then
			warn("[InventoryStore] opération en erreur pour", player.Name, ":", opError)
		end
		return "rejected", result
	elseif ok then
		profile.failures = 0
		adoptWallet(profile, written)
		if op then
			adoptItems(player, profile, written and written.items)
		end
		return "ok", result
	end
	noteFailure(player, profile)
	return "failed", nil
end

-- Cette méthode permet de lancer `runWrite` en la comptant pour BindToClose, puis de rendre toujours le tour d'écriture,
-- même si elle lève une erreur (le profil reste alors à écrire).
local function writeAndRelease(
	player: Player,
	profile: Profile,
	ds: DataStore,
	op: InventoryRules.Operation?
): (TransactStatus, any)
	savesInFlight += 1
	local okRun, outcome, result = pcall(runWrite, player, profile, ds, op)
	savesInFlight -= 1
	if not okRun then
		warn("[InventoryStore] écriture en erreur pour", player.Name, ":", outcome)
		noteFailure(player, profile)
		outcome, result = "failed", nil
	end
	publishWallet(player, profile)
	release(player, profile)
	return outcome, result
end

-- Cette méthode permet d'écrire l'inventaire d'un profil s'il a changé (item obtenu, équipement, gains, départ, arrêt),
-- une écriture à la fois (InventoryRules.mergeForSave) ; un changement arrivé pendant l'écriture en relance une.
function saveProfile(player: Player, profile: Profile)
	local ds = getStore()
	if not (ds and profile.loaded and profile.canSave and profile.dirty) or profile.saving then
		return
	end
	profile.saving = true
	writeAndRelease(player, profile, ds :: DataStore, nil)
end

-- Cette méthode permet d'appliquer une transaction au solde de session de Studio (sans accès aux API) : même fusion
-- pure, en mémoire, jamais écrite.
local function transactSession(player: Player, profile: Profile, op: InventoryRules.Operation): (TransactStatus, any)
	profile.seq += 1
	local change = { session = profile.session, batches = {}, upTo = profile.seq }
	local record = InventoryRules.payload(profile.stored, nil, profile.wallet, profile.progress, profile.missions)
	local okOp, written, status, result = pcall(InventoryRules.mergeForSave, record, profile.stored, nil, change, op)
	if not okOp then
		warn("[InventoryStore] opération en erreur pour", player.Name, ":", written)
		return "rejected", "error"
	end
	if status ~= "applied" or not written then
		return "rejected", result
	end
	profile.wallet = WalletRules.read(written.wallet)
	profile.progress = LevelRules.read(written.progress)
	profile.missions = MissionRules.read(written.missions)
	adoptItems(player, profile, written.items)
	publishWallet(player, profile)
	return "ok", result
end

-- Cette méthode permet d'appliquer une opération pure à l'enregistrement stocké d'un joueur (portefeuille et objets) en
-- une UpdateAsync immédiate, après ses autres écritures ; rend l'issue et le résultat (contrat : docs/architecture.md).
function InventoryStore.transact(player: Player, op: InventoryRules.Operation): (TransactStatus, any)
	local profile = profiles[player]
	if profile and profile.loaded and profile.sessionOnly then
		return transactSession(player, profile, op)
	end
	local ds = getStore()
	if not (ds and profile and profile.loaded and profile.canSave) then
		return "loading", nil
	end
	local p = profile :: Profile
	acquire(p)
	if not p.canSave then
		-- Format inconnu trouvé par l'écriture précédente pendant l'attente
		release(player, p)
		return "loading", nil
	end
	return writeAndRelease(player, p, ds :: DataStore, op)
end

-- Cette méthode permet d'écrire l'inventaire d'un joueur inscrit s'il a changé (cf. saveProfile).
function InventoryStore.save(player: Player)
	local profile = profiles[player]
	if profile then
		saveProfile(player, profile)
	end
end

-- Cette méthode permet d'inscrire un joueur lorsqu'il arrive, avant le chargement DataStore : inventaire par défaut (et
-- admin) publié tout de suite, pour que le client n'attende pas le DataStore ; un nouveau sac (réapparition) est
-- resynchronisé.
function InventoryStore.setup(player: Player)
	local profile: Profile = {
		stored = {},
		owned = {},
		equipped = nil,
		chosen = {},
		resolved = {},
		loaded = false,
		dirty = false,
		saving = false,
		waiters = {},
		lastSaveAt = -math.huge,
		canSave = false,
		failures = 0,
		wallet = WalletRules.empty(),
		session = HttpService:GenerateGUID(false),
		seq = 0,
		batches = {},
		gains = 0,
		sessionOnly = false,
		loadFailed = false,
		progress = LevelRules.empty(),
		missions = MissionRules.empty(),
		missionGains = nil,
	}
	profiles[player] = profile
	refresh(player, profile)
	player.ChildAdded:Connect(function(child)
		if child:IsA("Backpack") then
			task.spawn(InventoryStore.syncTools, player)
		end
	end)
	if RunService:IsStudio() then
		player:GetAttributeChangedSignal(DEBUG_ATTRIBUTE):Connect(function()
			if profiles[player] == profile then
				refresh(player, profile)
			end
		end)
	end
end

-- Cette méthode permet de charger l'inventaire sauvegardé d'un joueur lorsqu'il arrive ; un échec de lecture (ou des
-- données d'une version plus récente) garde l'inventaire par défaut et coupe la sauvegarde pour la session, pour ne pas
-- écraser ses vraies données.
function InventoryStore.load(player: Player)
	local profile = profiles[player]
	if not profile then
		return
	end
	local ds = getStore()
	local ok, data = false, nil
	if ds then
		ok, data = withRetry(function()
			return ds:GetAsync(tostring(player.UserId))
		end)
	end
	if profiles[player] ~= profile then
		return -- parti pendant le chargement
	end
	local stored, canSave, equipped, wallet, progress, missions = InventoryRules.loadOutcome(ok, data)
	profile.stored = stored
	profile.canSave = canSave
	profile.wallet = wallet
	profile.progress = progress
	profile.missions = missions
	profile.loadFailed = not ok
	-- Rien d'enregistré : nil, pour qu'une sauvegarde garde l'équipement qu'un autre serveur aurait écrit entre-temps
	profile.equipped = if next(equipped) ~= nil then equipped else nil
	profile.loaded = true
	-- Portefeuille de crédits d'avant #736 : ses crédits achetés viennent d'être convertis en gemmes, à journaliser
	local converted = WalletRules.legacyGems(if ok and type(data) == "table" then data.wallet else nil)
	if converted > 0 then
		print("[InventoryStore] crédits achetés convertis en", converted, "gemmes pour", player.Name)
	end
	if not canSave then
		-- Pas d'attribut `Dollars` non plus : le menu reste sur « — »
		warn("[InventoryStore] chargement impossible pour", player.Name, "— inventaire par défaut, non sauvegardé")
	end
	refresh(player, profile)
	publishWallet(player, profile)
end

-- Cette méthode permet de lire le solde d'une monnaie d'un joueur (stocké connu, plus les dollars pas encore écrits)
-- lorsqu'un système serveur le consulte (WalletStore.balance) ; nil tant qu'il n'est pas chargé ou si son chargement a
-- échoué.
function InventoryStore.balance(player: Player, currency: WalletRules.Currency): number?
	local profile = profiles[player]
	if not walletReady(profile) then
		return nil
	end
	return walletBalance(profile :: Profile, currency)
end

-- Cette méthode permet de lire la progression stockée connue d'un joueur (#728, copie) lorsqu'un système serveur la
-- consulte (caisses de palier à ouvrir) ; nil tant qu'elle n'est pas chargée ou ne peut pas changer.
function InventoryStore.progress(player: Player): LevelRules.Progress?
	local profile = profiles[player]
	if not walletReady(profile) then
		return nil
	end
	return LevelRules.read((profile :: Profile).progress)
end

-- Cette méthode permet de lire les missions d'un joueur (#731, copie, avancée pas encore écrite comprise) et le dernier
-- jour de « Se connecter » récupéré lorsqu'un système serveur les consulte ; nil si elles ne peuvent pas changer.
function InventoryStore.missions(player: Player): (MissionRules.Missions?, number?)
	local profile = profiles[player]
	if not walletReady(profile) then
		return nil, nil
	end
	return missionState(profile :: Profile)
end

-- Cette méthode permet d'ajouter une avancée aux missions d'un joueur (#731, MissionService), écrite en lot numéroté
-- GAINS_SAVE_DELAY s plus tard avec ses gains ; rend les missions avant et après, nil si elles ne peuvent pas changer.
function InventoryStore.addMissions(
	player: Player,
	delta: MissionRules.Delta
): (MissionRules.Missions?, MissionRules.Missions?)
	local profile = profiles[player]
	if not walletReady(profile) then
		return nil, nil
	end
	local p = profile :: Profile
	local before = missionState(p)
	if p.sessionOnly then
		p.missions, p.wallet.rewardDay = MissionRules.apply(p.missions, p.wallet.rewardDay, delta)
	else
		if p.missionGains and p.missionGains.day ~= delta.day then
			-- Minuit UTC passé entre deux avancées : un lot par jour
			closeBatch(p)
		end
		p.missionGains = MissionRules.mergeDeltas(p.missionGains, delta)
		p.dirty = true
		queueSave(player, p, GAINS_SAVE_DELAY)
	end
	publishWallet(player, p)
	return before, (missionState(p))
end

-- Cette méthode permet de savoir si la lecture de l'inventaire d'un joueur est terminée (réussie ou non) lorsqu'un reçu
-- Robux (#395) attend la fin du chargement avant de décider.
function InventoryStore.isLoaded(player: Player): boolean
	local profile = profiles[player]
	return profile ~= nil and profile.loaded
end

-- Cette méthode permet de savoir si le solde d'un joueur peut changer lorsqu'un système serveur s'apprête à donner ou
-- faire payer (WalletStore.canChange).
function InventoryStore.canChangeWallet(player: Player): boolean
	return walletReady(profiles[player])
end

-- Cette méthode permet de créditer des dollars (gain en jouant, debug ; WalletStore.addDollars), écrits en lot numéroté
-- GAINS_SAVE_DELAY s plus tard et écrêtés au plafond du solde ; rend le montant crédité (0 si le montant est invalide
-- ou le solde au plafond), nil si le solde ne peut pas changer.
function InventoryStore.addDollars(player: Player, amount: number): number?
	local profile = profiles[player]
	if not walletReady(profile) then
		return nil
	end
	local p = profile :: Profile
	if not WalletRules.isAmount(amount) then
		return 0
	end
	local gain = math.min(amount, math.max(WalletRules.MAX_BALANCE - walletBalance(p, WalletRules.DOLLARS), 0))
	if gain <= 0 then
		return 0
	end
	if p.sessionOnly then
		-- Solde de session de Studio (DebugDollars) : en mémoire, jamais écrit
		p.wallet.dollars += gain
	else
		p.gains += gain
		p.dirty = true
		queueSave(player, p, GAINS_SAVE_DELAY)
	end
	publishWallet(player, p)
	return gain
end

-- Cette méthode permet, dans Studio sans accès aux API (lecture en échec, pas format refusé), de passer le portefeuille
-- d'un joueur en solde de session (départ, jamais écrit) lorsque `DebugDollars` ou `DebugGems` est posé.
function InventoryStore.startSessionWallet(player: Player)
	local profile = profiles[player]
	if profile and profile.loaded and profile.loadFailed and not profile.sessionOnly then
		profile.sessionOnly = true
		profile.wallet = WalletRules.empty()
		publishWallet(player, profile)
	end
end

-- Cette méthode permet de savoir si un item obtenu serait gardé lorsqu'une ouverture de caisse (#332) va le tirer :
-- inventaire chargé et sauvegardable (sinon `grant` refuse et le tirage serait perdu).
function InventoryStore.canGrant(player: Player): boolean
	local profile = profiles[player]
	return profile ~= nil and profile.loaded and profile.canSave
end

-- Cette méthode permet de donner un item à un joueur lorsqu'il l'obtient (boutique, déblocage : à venir, hors #267) :
-- ajouté, publié, sac mis à jour, écrit tout de suite. Refusé (false) tant que l'inventaire n'est pas chargé ou s'il ne
-- peut pas être sauvegardé (l'item serait perdu au départ), ou si l'id est inconnu ou déjà possédé.
function InventoryStore.grant(player: Player, id: string): boolean
	local profile = profiles[player]
	if not (profile and profile.loaded and profile.canSave) then
		return false
	end
	local stored, changed = InventoryRules.grant(profile.stored, id)
	if not changed then
		return false
	end
	profile.stored = stored
	profile.dirty = true
	refresh(player, profile)
	if profile.failures > 0 then
		-- Panne en cours : écrit avec le prochain essai, sans en lancer un de plus (#408)
		queueSave(player, profile)
	else
		task.spawn(saveProfile, player, profile)
	end
	return true
end

-- Cette méthode permet d'équiper une arme et son skin (nil : d'origine) lorsque le joueur clique à l'accueil (#280),
-- refusé avant le chargement, personnage en jeu ou item invalide (InventoryRules.equip) ; renvoie l'acceptation, le motif.
function InventoryStore.equip(player: Player, slot: any, weaponId: any, skinId: any): (boolean, string?)
	local profile = profiles[player]
	if not (profile and profile.loaded) then
		return false, "loading"
	end
	-- Personnage en jeu (vivant ou corps pas encore détruit) ou en chargement : on ne change d'équipement qu'au menu.
	-- Limite : mort en partie, corps détruit, avant la réapparition, un client modifié passe (docs/anticheat.md)
	local character = player.Character
	if (character and character.Parent) or spawningCheck(player) then
		return false, "in_round"
	end
	local equipped, reason = InventoryRules.equip(profile.equipped or {}, profile.owned, slot, weaponId, skinId)
	if not equipped then
		return false, reason
	end
	profile.equipped = equipped
	profile.chosen[slot] = equipped[slot]
	refresh(player, profile)
	if profile.canSave then
		profile.dirty = true
		-- Tout de suite si la dernière écriture date d'EQUIP_SAVE_SPACING, sinon une seule pour les clics rapprochés
		queueSave(player, profile)
	end
	return true
end

-- Cette méthode permet de vider le StarterPack lorsque le serveur démarre : une place Studio enregistrée avant #267 peut
-- encore y garder les Tools, que Roblox donnerait à tout joueur à chaque apparition.
local function clearStarterPack()
	for _, child in StarterPack:GetChildren() do
		if child:IsA("Tool") then
			warn("[InventoryStore] Tool " .. child.Name .. " retiré du StarterPack (distribué selon l'inventaire)")
			child:Destroy()
		end
	end
end

-- Motifs de refus d'un `EquipItem` qu'un client honnête n'envoie pas (il ne montre que les items possédés de chaque
-- emplacement) : journalisés. Les autres (chargement en cours, personnage en partie) tiennent au moment du clic.
local SUSPECT_REFUSALS = { unknown = true, wrong_slot = true, not_owned = true, wrong_skin = true }

-- Cette méthode permet de brancher le remote d'équipement (#280), le départ des joueurs et l'arrêt du serveur lorsque le
-- serveur démarre ; à l'arrêt, il attend les sauvegardes en vol et programmées (CLOSE_WAIT au plus). `onEquipped`
-- (analytics, #527) est appelé après chaque équipement accepté, avec l'id du skin (nil : d'origine), ou pour une tenue
-- (#543) avec l'id de la tenue en second (skin nil).
function InventoryStore.init(
	equipRemote: RemoteEvent,
	isSpawning: (Player) -> boolean,
	onEquipped: ((player: Player, skinId: string?, outfitId: string?) -> ())?
)
	clearStarterPack()
	spawningCheck = isSpawning
	equipRemote.OnServerEvent:Connect(function(player: Player, slot: any, weaponId: any, skinId: any)
		-- Garde commune (#170) : débit, emplacement connu, ids bornés
		if not CheatLog.admit(player, equipRemote.Name, slot, weaponId, skinId) then
			return
		end
		local skin = if skinId == "" then nil else skinId
		local ok, reason = InventoryStore.equip(player, slot, weaponId, skin)
		if ok and onEquipped then
			if slot == InventoryRules.OUTFIT_SLOT then
				-- Retour à la tenue d'origine ("" ou OUTFIT_NONE) : pas de tenue équipée à compter
				local outfitId = InventoryRules.outfitOf(InventoryStore.equipped(player))
				if outfitId then
					onEquipped(player, nil, outfitId)
				end
			elseif slot == InventoryRules.EFFECT_SLOT then
				-- Effet de tir (#566) : compté comme un item de caisse équipé (étape Skin équipé du funnel du shop)
				local effectId = InventoryRules.effectOf(InventoryStore.equipped(player))
				if effectId then
					onEquipped(player, effectId)
				end
			else
				onEquipped(player, skin)
			end
		end
		if not ok and reason and SUSPECT_REFUSALS[reason] then
			CheatLog.report(
				Participants.fromPlayer(player),
				CheatLog.Category.INVENTORY,
				CheatLog.Severity.LOW,
				string.format("équipement refusé (%s) : %s %s %s", reason, slot, weaponId, skinId)
			)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		local profile = profiles[player]
		profiles[player] = nil
		if profile then
			-- Les échecs du joueur connecté ne comptent pas dans l'abandon de son profil une fois parti (cf. retryDelay)
			profile.failures = 0
			saveProfile(player, profile)
		end
	end)
	game:BindToClose(function()
		closing = true
		closeDeadline = os.clock() + CLOSE_WAIT
		-- Écritures programmées plus tard (joueurs partis compris) : lancées maintenant
		for profile, entry in pendingSaves do
			pendingSaves[profile] = nil
			task.spawn(saveProfile, entry.player, profile)
		end
		for player, profile in profiles do
			task.spawn(saveProfile, player, profile)
		end
		-- Nouveaux essais programmés par `release` (échec, changement pendant l'écriture) attendus jusqu'à closeDeadline,
		-- une écriture lancée avant et encore en vol CLOSE_IN_FLIGHT_GRACE s de plus (une transaction attend son issue)
		while
			(savesInFlight > 0 and os.clock() < closeDeadline + CLOSE_IN_FLIGHT_GRACE)
			or (next(pendingSaves) ~= nil and os.clock() < closeDeadline)
		do
			task.wait(0.1)
		end
	end)
end

return InventoryStore
