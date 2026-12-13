-- Tutoriel fait ou non (#702) : DataStore `PlayerTutorial_v1`, une clé par joueur (UserId, effaçable avec ses autres
-- données, RTBF), valeur `{ schemaVersion = 1, doneAt = os.time() }` écrite une fois, à la fin du premier tutoriel.
-- La décision « première visite » se prend dans TutorialRules.needsTutorial (ce module ne fait que lire et écrire).
-- Studio : attribut Workspace `DebugTutorialProfile` (posé en mode Edit avant le playtest, ou en contexte Server avant
-- l'arrivée du joueur) = "new" (aucun enregistrement, aucune stat : compte neuf) ou "existing" (pas d'enregistrement
-- du tutoriel, mais des stats : joueur d'avant #702) ; remplace la lecture, rien n'est écrit.
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TutorialRules = require(ReplicatedStorage.Shared.TutorialRules)

local TutorialStore = {}

local STORE_NAME = "PlayerTutorial_v1"
local SCHEMA_VERSION = 1
TutorialStore.DEBUG_ATTRIBUTE = "DebugTutorialProfile"

local store: DataStore? = nil

-- Cette méthode permet d'ouvrir le DataStore une seule fois lorsqu'il sert pour la première fois ; nil si les services
-- sont coupés.
local function getStore(): DataStore?
	if store then
		return store
	end
	local ok, result = pcall(DataStoreService.GetDataStore, DataStoreService, STORE_NAME)
	if ok then
		store = result
	end
	return store
end

-- Cette méthode permet de lire ou d'écrire le DataStore avec trois essais espacés lorsque le réseau ou les quotas
-- refusent une requête ; renvoie la réussite et le résultat.
local function withRetry(fn: () -> any): (boolean, any)
	for attempt = 1, 3 do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		if attempt < 3 then
			task.wait(2 ^ attempt)
		end
	end
	return false, nil
end

-- Cette méthode permet de lire le profil de debug de Studio lorsqu'il remplace la lecture ; nil hors Studio ou sans
-- attribut.
function TutorialStore.debugProfile(): string?
	if not RunService:IsStudio() then
		return nil
	end
	local value = workspace:GetAttribute(TutorialStore.DEBUG_ATTRIBUTE)
	return if value == "new" or value == "existing" then value else nil
end

-- Cette méthode permet de lire si un joueur a déjà fait le tutoriel lorsqu'il arrive (bloquant, trois essais) :
-- "done", "none" (jamais écrit) ou "unknown" (lecture en échec).
function TutorialStore.load(player: Player): TutorialRules.Record
	if TutorialStore.debugProfile() then
		return "none"
	end
	local ds = getStore()
	if not ds then
		return "unknown"
	end
	local ok, data = withRetry(function()
		return ds:GetAsync(tostring(player.UserId))
	end)
	if not ok then
		return "unknown"
	end
	return if data == nil then "none" else "done"
end

-- Cette méthode permet de retenir que le joueur a fini le tutoriel lorsqu'il en sort (bloquant, trois essais) ; un
-- échec est signalé sans suite (il le reverrait à sa prochaine visite s'il n'avait toujours aucune stat).
function TutorialStore.markDone(player: Player)
	if TutorialStore.debugProfile() then
		return
	end
	local ds = getStore()
	if not ds then
		return
	end
	local ok = withRetry(function()
		return ds:SetAsync(tostring(player.UserId), { schemaVersion = SCHEMA_VERSION, doneAt = os.time() }, {
			player.UserId,
		})
	end)
	if not ok then
		warn("[TutorialStore] tutoriel fini non enregistré pour", player.Name)
	end
end

return TutorialStore
