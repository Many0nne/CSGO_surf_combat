-- Clip de la partie (#499), côté serveur : la meilleure action de la manche est rejouée chez tous à la fin, en 1re
-- personne du tireur, à partir de données (aucune vidéo, rien d'envoyé en continu).
-- - Pendant la manche : piste de chaque participant (positions acceptées par CharacterSync, joueurs et bots) et tirs
--   acceptés gardés dans des tampons de taille fixe (HighlightClipRules), sans changer le rembobinage (#173) ; armes
--   sorties et rangées journalisées (changements d'arme du tireur rejoués).
-- - À chaque kill crédité : notation (HighlightRules). Un kill qui bat le record de la manche est figé POST_ROLL plus
--   tard : le clip montre tous les kills de sa chaîne, en plans séparés par des coupes (HighlightRules.spans). Pistes des
--   plans copiées, apparence des personnages gardée (clone sans scripts, même si le joueur part), et tampon caméra
--   demandé au client du tireur (remote HighlightPov ; seulement ce qui n'a pas déjà été reçu pour cette chaîne), recalé
--   sur l'historique serveur ; refusé, absent ou tireur bot : POV reconstruit depuis la position, le cap et les tirs
--   serveur (tangage dégradé).
-- - Fin de manche (RoundManager.endRound) : `take` finit le record en cours s'il y en a un, rend le clip retenu (diffusé
--   dans RoundResult) et publie les figurants dans ReplicatedStorage ; `reset` (retour à idle) oublie tout.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local HighlightClipRules = require(ReplicatedStorage.Shared.HighlightClipRules)
local MathRules = require(ReplicatedStorage.Shared.MathRules)
local SlicedWork = require(ReplicatedStorage.Shared.SlicedWork)
local WeaponConfig = require(ReplicatedStorage.Shared.WeaponConfig)
local WeaponThirdPerson = require(ReplicatedStorage.Shared.WeaponThirdPerson)
local CheatLog = require(script.Parent.CheatLog)
local HighlightRules = require(script.Parent.HighlightRules)
local Participants = require(script.Parent.Participants)

type Participant = Participants.Participant
type Kill = HighlightRules.Kill
type Span = HighlightRules.Span
type CameraRow = HighlightClipRules.CameraRow

-- Dossier des figurants publiés pour la lecture (ReplicatedStorage), un modèle par participant nommé par son id.
local ACTORS_FOLDER = "HighlightActors"
-- Attente maximale (s) du tampon caméra du tireur ; au-delà, POV reconstruit par le serveur.
local POV_TIMEOUT = 3
-- Calcul maximal (s) par frame pendant la copie des pistes d'un record
local FREEZE_BUDGET = 0.003
-- Écart (s) entre le dernier coup reçu et la mort au-delà duquel la mort est une chute provoquée (exclue).
local FALL_DELAY = 0.5
-- Âge maximal (s) du flick d'une touche pour qu'il compte dans le kill qu'elle donne.
local FLICK_MAX_AGE = 0.5

export type Deps = {
	enabled: boolean,
	povRemote: RemoteEvent,
	isActive: () -> boolean,
	-- Outil en main d'un participant (arme du clip), skin équipé d'un outil (viewmodel du clip), sol sous une position
	toolOf: (Participant) -> Tool?,
	skinOf: (Participant, string) -> string?,
	isAirborne: (Vector3) -> boolean,
}

-- Observateur des évènements de combat (enregistreur de partie, #582) : prévenu de chaque tir, arme, kill et mort reçus,
-- même hors manche active et sur un serveur d'entraînement (avant les filtres du clip).
export type Observer = {
	onShot: (Participant, number, Vector3, boolean) -> (),
	onEquip: (Participant, string?, string?) -> (),
	onKill: (Participant, Participant, { weapon: string?, headshot: boolean, at: number? }) -> (),
	onDeath: (Participant) -> (),
}

type Meta = { direction: Vector3?, tool: string?, weapon: string, skinId: string? }
type Pending = { id: number, windows: { Span }, done: (rows: { CameraRow }?) -> () }
-- Record à figer : son numéro (`token`), les kills rejoués et leur tireur
type Record = { token: number, chain: { Kill }, dropped: Kill?, killer: Participant }
-- Caméra reçue d'un tireur sur une fenêtre (échantillons en temps absolus ; aucun si elle a été refusée)
type Take = { start: number, stop: number, rows: { CameraRow }, trusted: boolean }

local HighlightService = {}

-- Hauteur sondée (studs) sous la racine pour décider qu'un personnage est en l'air (racine ~3 studs au-dessus des pieds),
-- lue par la sonde de init.server (deps.isAirborne).
HighlightService.AIR_PROBE = 4.5

local deps: Deps? = nil
local observer: Observer? = nil
local tracks: { [number]: HighlightClipRules.Track } = {}
local shots: { [number]: HighlightClipRules.ShotRing } = {}
local equips: { [number]: HighlightClipRules.EquipRing } = {}
-- Personnage → id de participant (posé à l'apparition), pour les positions relayées par CharacterSync
local owners: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local names: { [number]: string } = {}
local kills: { Kill } = {}
local metas: { [Kill]: Meta } = {}
local streaks: { [number]: number } = {}
local flicks: { [number]: { at: number, flick: boolean } } = {}
local bestScore: number? = nil
-- Numéro du record en cours de figeage : un record plus récent périme le précédent
local token = 0
-- Record noté dont le clip n'est pas encore retenu (nil : rien en cours)
local freezing: Record? = nil
-- Caméras reçues pendant la manche, par tireur
local cameras: { [number]: { Take } } = {}
local clip: HighlightClipRules.Clip? = nil
local pending: { [Player]: Pending } = {}
local nextPovId = 0
local appearances: Folder? = nil -- ServerStorage : apparence de chaque participant de la manche
local published: Folder? = nil -- ReplicatedStorage : figurants du clip pendant le résultat

-- Cette méthode permet d'écrire une ligne préfixée dans la sortie de Studio lorsque le clip avance (rien en jeu publié).
local function log(text: string)
	if RunService:IsStudio() then
		print("[Highlight] " .. text)
	end
end

-- Cette méthode permet de retrouver (ou créer) le dossier des apparences lorsqu'un personnage est gardé.
local function appearanceFolder(): Folder
	local folder = appearances
	if folder and folder.Parent then
		return folder
	end
	local created = Instance.new("Folder")
	created.Name = "HighlightAppearances"
	created.Parent = ServerStorage
	appearances = created
	return created
end

-- Cette méthode permet de garder l'apparence d'un participant (clone du personnage sans scripts, outils, bouclier ni
-- sons hors ceux de l'arme 3P, tirés pendant le rejeu ; humanoïde en vie, racine seule ancrée) lorsqu'il meurt ou
-- qu'un record est figé ; une fois par manche.
-- Renvoie true si une copie a été faite (rien si déjà gardée, sans personnage, ou personnage déjà retiré du jeu).
local function keepAppearance(id: number, char: Model?): boolean
	local folder = appearanceFolder()
	if not char or not char.Parent or folder:FindFirstChild(tostring(id)) then
		return false
	end
	local wasArchivable = char.Archivable
	char.Archivable = true
	local ok, copy = pcall(char.Clone, char)
	char.Archivable = wasArchivable
	if not ok or not copy then
		return false
	end
	local gun = copy:FindFirstChild(WeaponThirdPerson.MODEL_NAME)
	for _, inst in copy:GetDescendants() do
		if
			inst:IsA("LuaSourceContainer")
			or inst:IsA("Tool")
			or inst:IsA("ForceField")
			or (inst:IsA("Sound") and not (gun and inst:IsDescendantOf(gun)))
			or inst:IsA("BillboardGui")
		then
			inst:Destroy()
		elseif inst:IsA("BasePart") then
			inst.Anchored = inst.Name == "HumanoidRootPart"
			inst.CanCollide = false
			inst.CanQuery = false
			inst.CanTouch = false
		end
	end
	local humanoid = copy:FindFirstChildOfClass("Humanoid")
	if humanoid then
		-- Copié à la mort : remis en vie, sinon le figurant se désarticule chez le client
		humanoid.BreakJointsOnDeath = false
		humanoid.Health = humanoid.MaxHealth
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
	copy.Name = tostring(id)
	copy.Parent = folder
	return true
end

-- Copies d'apparence en attente (#607) : une par frame en tâche de fond, toutes d'un coup si la manche finit avant
local copyQueue: { { id: number, char: Model } } = {}
local copying = false

-- Cette méthode permet de faire la prochaine copie en attente lorsqu'une frame passe ou que la manche finit (celles
-- devenues inutiles sont sautées) ; renvoie false quand la file est vide.
local function copyNext(): boolean
	while true do
		local item = table.remove(copyQueue, 1)
		if not item then
			return false
		end
		if keepAppearance(item.id, item.char) then
			return true
		end
	end
end

-- Cette méthode permet de mettre en file les apparences des personnages en jeu lorsqu'un record est figé : une copie
-- par frame en tâche de fond (#607 : jusqu'à 14 copies d'environ 100 instances tombaient dans la même frame).
local function queueAppearances(list: { { id: number, char: Model } })
	for _, item in list do
		table.insert(copyQueue, item)
	end
	if copying then
		return
	end
	copying = true
	task.spawn(function()
		while copyNext() do
			task.wait()
		end
		copying = false
	end)
end

-- Cette méthode permet de lire la position de la racine d'un personnage lorsqu'un kill est noté (nil sans racine).
local function rootOf(char: Model?): Vector3?
	local root = char and char:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.Position else nil
end

-- Cette méthode permet de mesurer la vitesse horizontale récente d'un participant (studs/s) sur sa piste lorsqu'un kill
-- est noté ; 0 sans deux positions récentes.
local function speedOf(id: number, now: number): number
	local track = tracks[id]
	if not track then
		return 0
	end
	local a = HighlightClipRules.trackAt(track, now - 0.15)
	local b = HighlightClipRules.trackAt(track, now)
	if not a or not b then
		return 0
	end
	return MathRules.horizontalLength(b - a) / 0.15
end

-- Fenêtre (s) de la vitesse lue pour les missions du jour (#731) : assez longue pour que l'écart d'arrivée des paquets
-- (20 Hz) ne la fausse que de quelques pour cent
local MISSION_SPEED_WINDOW = 0.3

-- Cette méthode permet de lire la vitesse horizontale (studs/s, l'« U/S » du compteur) d'un participant, mesurée sur ses
-- positions acceptées par le serveur, lorsqu'un kill compte pour une mission du jour (#731) ; 0 si inconnue.
function HighlightService.horizontalSpeed(participant: Participant): number
	local track = tracks[participant.id]
	if not track then
		return 0
	end
	return HighlightClipRules.trackSpeed(track, workspace:GetServerTimeNow(), MISSION_SPEED_WINDOW)
end

-- ── Pistes et tirs ─────────────────────────────────────────────────────────

-- Cette méthode permet d'associer le personnage d'un participant à son id lorsqu'il apparaît (positions relayées par
-- CharacterSync, qui ne connaît que le personnage).
function HighlightService.track(participant: Participant, char: Model)
	owners[char] = participant.id
	names[participant.id] = participant.name
end

-- Cette méthode permet d'ajouter une position acceptée à la piste de son participant lorsque CharacterSync la pose ;
-- seulement en manche active (aucun coût au menu, à l'entraînement ni pendant le résultat).
function HighlightService.recordPosition(char: Model, pos: Vector3, yaw: number, stamp: number)
	local d = deps
	if not d or not d.enabled or not d.isActive() then
		return
	end
	local id = owners[char]
	if not id then
		return
	end
	local track = tracks[id]
	if not track then
		track = HighlightClipRules.newTrack()
		tracks[id] = track
	end
	HighlightClipRules.recordTrack(track, stamp, pos, yaw)
end

-- Cette méthode permet de retenir un tir accepté (instant serveur ; `aimed` faux pour un coup de couteau, dont la
-- direction est celle de la racine) lorsqu'il est relayé ou porté.
function HighlightService.noteShot(participant: Participant, direction: Vector3, shotTime: number?, aimed: boolean?)
	if not MathRules.isFiniteVector3(direction) then
		return
	end
	local now = workspace:GetServerTimeNow()
	-- Instant du tir annoncé par le client (celui de sa caméra), s'il est plausible ; sinon l'arrivée
	local t = if MathRules.isFinite(shotTime) and math.abs((shotTime :: number) - now) < 1
		then shotTime :: number
		else now
	if observer then
		observer.onShot(participant, t, direction, aimed ~= false)
	end
	local d = deps
	if not d or not d.enabled or not d.isActive() then
		return
	end
	local ring = shots[participant.id]
	if not ring then
		ring = HighlightClipRules.newShotRing()
		shots[participant.id] = ring
	end
	HighlightClipRules.pushShot(ring, t, if direction.Magnitude > 1e-6 then direction.Unit else direction, aimed)
end

-- Cette méthode permet de retenir l'arme sortie (outil, skin) ou rangée (outil nil) d'un participant lorsque le serveur
-- la voit arriver dans son personnage ou en partir ; aussi hors manche active (l'arme en main au début du clip).
function HighlightService.noteEquip(participant: Participant, toolName: string?, skinId: string?)
	if observer then
		observer.onEquip(participant, toolName, skinId)
	end
	local d = deps
	if not d or not d.enabled then
		return
	end
	local ring = equips[participant.id]
	if not ring then
		ring = HighlightClipRules.newEquipRing()
		equips[participant.id] = ring
	end
	HighlightClipRules.pushEquip(ring, workspace:GetServerTimeNow(), toolName, skinId)
end

-- Cette méthode permet de retenir si la dernière touche d'un participant suivait un flick (AimStats) lorsqu'elle est
-- comptée ; lu par le kill qu'elle donne.
function HighlightService.noteFlick(participant: Participant, flick: boolean)
	flicks[participant.id] = { at = os.clock(), flick = flick }
end

-- Cette méthode permet de noter la mort d'un participant (série remise à zéro, apparence gardée tant que le personnage
-- existe) lorsqu'il meurt, avant la destruction de son corps.
function HighlightService.onDeath(participant: Participant, char: Model)
	if observer then
		observer.onDeath(participant)
	end
	local d = deps
	if not d or not d.enabled or not d.isActive() then
		return
	end
	streaks[participant.id] = 0
	keepAppearance(participant.id, char)
end

-- ── Figeage d'un record ────────────────────────────────────────────────────

-- Cette méthode permet de demander au client du tireur sa caméra sur des fenêtres lorsqu'un record est figé ; `done`
-- reçoit les échantillons décodés, ou nil (pas de réponse dans POV_TIMEOUT, réponse illisible, joueur parti).
local function requestPov(player: Player, windows: { Span }, done: (rows: { CameraRow }?) -> ())
	local d = deps :: Deps
	nextPovId += 1
	local id = nextPovId
	local previous = pending[player]
	if previous then
		previous.done(nil)
	end
	pending[player] = { id = id, windows = windows, done = done }
	-- Fenêtres à plat : début, fin, début, fin…
	local bounds = {}
	for _, window in windows do
		table.insert(bounds, window.start)
		table.insert(bounds, window.stop)
	end
	d.povRemote:FireClient(player, id, bounds)
	task.delay(POV_TIMEOUT, function()
		local current = pending[player]
		if current and current.id == id then
			pending[player] = nil
			log("caméra du tireur sans réponse : POV reconstruit")
			done(nil)
		end
	end)
end

-- Cette méthode permet de recevoir la caméra renvoyée par un client lorsqu'elle arrive : seulement en réponse à la
-- demande en attente (même numéro), décodée et bornée par la durée demandée ; une série illisible est journalisée
-- (gravité faible).
local function onPovReceived(player: Player, id: any, text: any)
	local current = pending[player]
	if not current or current.id ~= id then
		return
	end
	pending[player] = nil
	local rows, why = HighlightClipRules.decodeSeries(
		text,
		HighlightClipRules.CAMERA_SCALES,
		HighlightClipRules.maxCameraRows(current.windows)
	)
	if not rows then
		CheatLog.report(
			Participants.fromPlayer(player),
			CheatLog.Category.REMOTE_ARGS,
			CheatLog.Severity.LOW,
			"caméra du clip illisible : " .. tostring(why),
			"highlightPov"
		)
		current.done(nil)
		return
	end
	local camera: { CameraRow } = {}
	for _, row in rows do
		if row then
			table.insert(camera, row :: { number })
		end
	end
	current.done(camera)
end

-- Cette méthode permet de lire la position et le cap d'un participant sur sa piste lorsque le clip est figé ; `limit` :
-- instant au-delà duquel le monde reste figé (manche finie avant la fin du clip).
local function trackReader(id: number, limit: number): (number) -> (Vector3?, number?)
	local track = tracks[id]
	return function(t: number)
		if not track then
			return nil, nil
		end
		return HighlightClipRules.trackAt(track, math.min(t, limit))
	end
end

-- Cette méthode permet de lister la caméra déjà acceptée d'un tireur juste avant l'instant `before` lorsque la suite de
-- sa chaîne est recalée ; `seconds` : durée d'échantillons au plus, dans l'ordre, temps relatifs à `base`.
local function acceptedBefore(killerId: number, before: number, seconds: number, base: number): { CameraRow }
	local accepted: { CameraRow } = {}
	local received: { Take } = cameras[killerId] or {}
	for _, take in received do
		for _, row in take.rows do
			if row[1] < before then
				table.insert(accepted, row)
			end
		end
	end
	table.sort(accepted, function(a, b)
		return a[1] < b[1]
	end)
	local out: { CameraRow } = {}
	for i = math.max(#accepted - math.floor(seconds * HighlightClipRules.CAMERA_HZ), 0) + 1, #accepted do
		local row = table.clone(accepted[i])
		row[1] -= base
		if #out == 0 or row[1] > out[#out][1] then
			table.insert(out, row)
		end
	end
	return out
end

-- Cette méthode permet de ranger la caméra reçue d'un tireur lorsqu'elle répond à une demande : gardée si elle colle à
-- l'historique serveur (checkPov), sinon ces fenêtres sont marquées refusées (POV serveur, plus redemandées).
local function keepCamera(killer: Participant, windows: { Span }, rows: { CameraRow })
	local base = windows[1].start
	local asked = 0
	for _, window in windows do
		asked += window.stop - window.start
	end
	-- Recalée avec la caméra déjà acceptée de la chaîne, sur POV_REQUEST_SECONDS au plus (la fenêtre d'un clip) : seule, une
	-- suite de 2 s serait refusée pour une brève correction réseau, et une réponse vide parce que le tireur vient de mourir
	local joined = acceptedBefore(
		killer.id,
		base + (if rows[1] then rows[1][1] else 0),
		HighlightClipRules.POV_REQUEST_SECONDS - asked,
		base
	)
	table.move(rows, 1, #rows, #joined + 1, joined)
	local fired: { HighlightClipRules.Shot } = {}
	local ring = shots[killer.id]
	if ring then
		for _, window in windows do
			for _, shot in HighlightClipRules.shotsIn(ring, window.start, window.stop) do
				table.insert(fired, shot)
			end
		end
	end
	local at = trackReader(killer.id, math.huge)
	local ok, why = HighlightClipRules.checkPov(joined, base, function(t)
		return (at(t))
	end, fired)
	if not ok then
		log("caméra du tireur refusée (" .. tostring(why) .. ") : POV reconstruit")
		if killer.player then
			CheatLog.report(
				killer,
				CheatLog.Category.AIM,
				CheatLog.Severity.LOW,
				"caméra du clip écartée : " .. tostring(why),
				"highlightPov"
			)
		end
	end
	local takes = cameras[killer.id]
	if not takes then
		takes = {}
		cameras[killer.id] = takes
	end
	for _, row in rows do
		row[1] += base
	end
	local margin = HighlightClipRules.POV_MAX_GAP
	for _, window in windows do
		local kept: { CameraRow } = {}
		if ok then
			for _, row in rows do
				if row[1] >= window.start - margin and row[1] <= window.stop + margin then
					table.insert(kept, row)
				end
			end
		end
		table.insert(takes, { start = window.start, stop = window.stop, rows = kept, trusted = ok })
	end
end

-- Cette méthode permet d'obtenir la caméra du tireur sur les plans d'un record lorsqu'il est figé, en ne demandant que ce
-- qui manque (POV_REQUEST_SECONDS au plus par demande) ; `done` : tout est reçu, ou une réponse manque.
local function gatherCamera(record: Record, spans: { Span }, done: () -> ())
	local killer = record.killer
	local player = killer.player
	local takes = cameras[killer.id]
	if takes then
		-- Chaînes précédentes : jamais relues
		for i = #takes, 1, -1 do
			if takes[i].stop < spans[1].start then
				table.remove(takes, i)
			end
		end
	end
	local missing = HighlightClipRules.missingWindows(spans, (takes or {}) :: any)
	local batches = HighlightClipRules.requestBatches(missing)
	-- Cette méthode permet d'envoyer la demande suivante lorsque la précédente a reçu sa réponse.
	local function ask(index: number)
		local windows = batches[index]
		if not windows or record.token ~= token or not player or player.Parent ~= Players then
			done()
			return
		end
		requestPov(player, windows, function(rows)
			if not rows then
				done()
				return
			end
			keepCamera(killer, windows, rows)
			ask(index + 1)
		end)
	end
	ask(1)
end

-- Tout le clip sauf la caméra du tireur (temps du montage)
type Body = {
	actors: { { id: number, name: string, track: string } },
	shots: { { t: number, id: number, dir: Vector3? } },
	kills: { HighlightClipRules.Kill },
	equips: { HighlightClipRules.Equip },
}

-- Cette méthode permet de copier les pistes, tirs, kills et armes des plans d'un record lorsqu'il est figé. `step` est
-- appelé après chaque série : il peut céder la main, et rend false si le record est périmé (nil est alors rendu).
local function buildBody(
	record: Record,
	spans: { Span },
	segments: { HighlightClipRules.Segment },
	limit: number,
	step: () -> boolean
): Body?
	local killer = record.killer
	-- Apparences des participants encore en jeu (les morts ont été gardés à leur mort), copiées une par frame en tâche
	-- de fond : le clip est figé sans les attendre, take() fait les copies restantes si la manche finit avant
	local queued: { [number]: boolean } = {}
	local alive = {}
	for _, participant in Participants.all() do
		local char = Participants.characterOf(participant)
		if char then
			table.insert(alive, { id = participant.id, char = char })
			queued[participant.id] = true
		end
	end
	queueAppearances(alive)

	local body: Body = { actors = {}, shots = {}, kills = {}, equips = {} }
	local ranges = HighlightClipRules.rowRanges(segments, HighlightClipRules.ACTOR_HZ)
	local folder = appearanceFolder()
	local ids = {}
	for id in tracks do
		if id ~= killer.id and (queued[id] or folder:FindFirstChild(tostring(id))) then
			table.insert(ids, id)
		end
	end
	for _, id in ids do
		local rows: { HighlightClipRules.Row } = {}
		local present = false
		for i, span in spans do
			local part, any = HighlightClipRules.trackRows(
				tracks[id],
				span.start,
				ranges[i].count,
				HighlightClipRules.ACTOR_HZ,
				limit
			)
			present = present or any
			table.move(part, 1, #part, #rows + 1, rows)
		end
		if present then
			table.insert(body.actors, {
				id = id,
				name = names[id] or "?",
				track = HighlightClipRules.encodeSeries(rows, HighlightClipRules.ACTOR_SCALES),
			})
		end
		if not step() then
			return nil
		end
	end

	for id, ring in shots do
		for _, shot in HighlightClipRules.shotsIn(ring, spans[1].start, spans[#spans].stop) do
			local t = HighlightClipRules.clipTime(spans, segments, shot.t)
			if t then
				-- Direction des tirs visés : rayon de la balle rejoué ; couteau (direction de la racine) : aucun rayon
				table.insert(body.shots, { t = t, id = id, dir = if shot.aimed then shot.dir else nil })
			end
		end
	end
	for _, kill in record.chain do
		local t = HighlightClipRules.clipTime(spans, segments, kill.t)
		if not t then
			continue -- impossible : chaque kill tombe dans un plan (testé) ; la légende ne compte que les kills du clip
		end
		local each = metas[kill]
		table.insert(body.kills, {
			t = t,
			victimId = kill.victimId,
			victimName = names[kill.victimId],
			headshot = kill.headshot,
			direction = each and each.direction,
			weapon = each and each.weapon,
		})
	end
	-- Armes du tireur pendant le clip, pour rejouer ses changements d'arme
	if equips[killer.id] then
		body.equips = HighlightClipRules.montageEquips(equips[killer.id], spans, segments)
	end
	return body
end

-- Cette méthode permet de retenir le clip d'un record lorsque ses pistes sont copiées et sa caméra connue : POV du
-- client là où il a été reçu et accepté, reconstruit par le serveur ailleurs.
local function retain(
	record: Record,
	spans: { Span },
	segments: { HighlightClipRules.Segment },
	duration: number,
	limit: number,
	body: Body
)
	local killer = record.killer
	local meta = metas[record.chain[#record.chain]]
	local trusted: { Take } = {}
	local received: { Take } = cameras[killer.id] or {}
	for _, take in received do
		if take.trusted then
			table.insert(trusted, take)
		end
	end
	table.sort(trusted, function(a, b)
		return a.start < b.start
	end)
	local rows: { CameraRow } = {}
	for _, take in trusted do
		for _, row in take.rows do
			local last = rows[#rows]
			if not last or row[1] > last[1] then
				table.insert(rows, row)
			end
		end
	end
	local rebuilt = 0
	for _, window in HighlightClipRules.missingWindows(spans, trusted :: any) do
		rebuilt += window.stop - window.start
	end
	local fired = if shots[killer.id]
		then HighlightClipRules.shotsIn(shots[killer.id], spans[1].start, spans[#spans].stop)
		else {}
	local pov = HighlightClipRules.montagePov(spans, segments, rows, trackReader(killer.id, limit), fired)
	local encoded = HighlightClipRules.encodeSeries(pov, HighlightClipRules.POV_SCALES)
	clip = {
		version = HighlightClipRules.VERSION,
		duration = duration,
		segments = segments,
		killerId = killer.id,
		killerName = killer.name,
		weapon = meta and meta.weapon or "",
		tool = meta and meta.tool,
		skinId = meta and meta.skinId,
		degraded = rebuilt > 0,
		pov = encoded,
		actors = body.actors,
		shots = body.shots,
		kills = body.kills,
		equips = body.equips,
	} :: any
	if freezing == record then
		freezing = nil
	end
	local bytes = #encoded
	for _, actor in body.actors do
		bytes += #actor.track
	end
	log(
		string.format(
			"clip retenu : %s, %d kill(s), %.1f s en %d plan(s) (%.1f s réelles), %d figurant(s), POV %s, %.1f Ko",
			killer.name,
			#body.kills,
			duration,
			#spans,
			spans[#spans].stop - spans[1].start,
			#body.actors,
			if rebuilt == 0
				then "du client"
				elseif rebuilt >= duration - 0.01 then "serveur"
				else string.format("du client sauf %.1f s", rebuilt),
			bytes / 1024
		)
	)
end

-- Cette méthode permet de figer le clip d'un record lorsque sa fenêtre est passée : plans, pistes de tous les
-- participants (étalées sur plusieurs frames), tirs, kills de la chaîne, apparences, et caméra du tireur demandée en
-- parallèle. Le clip n'est retenu que si aucun record plus récent n'est arrivé entre-temps (`token`).
local function freeze(record: Record)
	local d = deps
	if record.token ~= token or not d or not d.isActive() then
		return
	end
	local spans = HighlightRules.spans(record.chain, record.dropped)
	local segments, duration = HighlightClipRules.montage(spans)
	local body: Body? = nil
	local cameraReady = false
	-- Cette méthode permet de retenir le clip lorsque les deux moitiés du travail sont finies.
	local function finish()
		if body and cameraReady and record.token == token then
			local startedAt = os.clock()
			retain(record, spans, segments, duration, math.huge, body)
			log(string.format("caméra du clip écrite en %.1f ms", (os.clock() - startedAt) * 1000))
		end
	end
	gatherCamera(record, spans, function()
		cameraReady = true
		finish()
	end)
	local slicer = SlicedWork.slicer("srv clip", FREEZE_BUDGET)
	local work, longest, sliceStart = 0, 0, os.clock()
	body = buildBody(record, spans, segments, math.huge, function()
		local before = os.clock()
		slicer.step()
		local after = os.clock()
		if after - before > 1e-3 then
			-- Main cédée : la tranche est finie
			work += before - sliceStart
			longest = math.max(longest, before - sliceStart)
			sliceStart = after
		end
		return record.token == token
	end)
	slicer.finish()
	local last = os.clock() - sliceStart
	log(
		string.format(
			"pistes du clip copiées en %.1f ms (tranche la plus longue %.1f ms)",
			(work + last) * 1000,
			math.max(longest, last) * 1000
		)
	)
	finish()
end

-- Cette méthode permet de finir tout de suite le record en cours de figeage lorsque la manche se termine (kill dans la
-- dernière seconde) : le monde reste figé à l'instant de la fin, la caméra déjà reçue est gardée et le reste est vu
-- depuis le serveur. Une erreur garde le clip précédent.
local function freezeNow(record: Record)
	local limit = workspace:GetServerTimeNow()
	local ok, err = pcall(function()
		local spans = HighlightRules.spans(record.chain, record.dropped)
		local segments, duration = HighlightClipRules.montage(spans)
		local body = buildBody(record, spans, segments, limit, function()
			return true
		end)
		retain(record, spans, segments, duration, limit, body :: Body)
	end)
	if not ok then
		warn("[HighlightService] dernier record perdu : " .. tostring(err))
	end
end

-- Cette méthode permet de noter un kill crédité lorsqu'il est compté (RoundManager) : contexte lu sur les personnages
-- (distance, en l'air, vitesse, arme), série et flick ; s'il bat le record de la manche, le clip est figé POST_ROLL
-- plus tard (fin de la fenêtre).
function HighlightService.onKill(
	victim: Participant,
	killer: Participant,
	hit: { weapon: string?, headshot: boolean, at: number? }
)
	if observer then
		observer.onKill(victim, killer, hit)
	end
	local d = deps
	if not d or not d.enabled or not d.isActive() then
		return
	end
	local now = workspace:GetServerTimeNow()
	local victimPos = rootOf(Participants.characterOf(victim))
	local killerChar = Participants.characterOf(killer)
	local killerPos = rootOf(killerChar)
	local streak = (streaks[killer.id] or 0) + 1
	streaks[killer.id] = streak
	local flick = flicks[killer.id]
	local weapon = hit.weapon or ""
	local config = WeaponConfig.Weapons[weapon]
	local tool = d.toolOf(killer)
	local kill: Kill = {
		killerId = killer.id,
		victimId = victim.id,
		t = now,
		headshot = hit.headshot,
		distance = if victimPos and killerPos then (victimPos - killerPos).Magnitude else 0,
		flick = flick ~= nil and flick.flick and os.clock() - flick.at <= FLICK_MAX_AGE,
		speed = speedOf(killer.id, now),
		killerAirborne = killerPos ~= nil and d.isAirborne(killerPos),
		victimAirborne = victimPos ~= nil and d.isAirborne(victimPos),
		-- AWP sans lunette : le serveur ne connaît pas l'état de la lunette, seul le couteau compte
		hardWeapon = config ~= nil and config.IsMelee == true,
		streak = streak,
		fall = hit.at == nil or os.clock() - hit.at > FALL_DELAY,
	}
	local recent = kills
	local score = HighlightRules.score(kill, recent)
	local chain, dropped = HighlightRules.shown(HighlightRules.chain(recent, kill))
	table.insert(kills, kill)
	metas[kill] = {
		direction = if victimPos
				and killerPos
				and (victimPos - killerPos).Magnitude > 0.01
			then (victimPos - killerPos).Unit
			else nil,
		weapon = weapon,
		tool = tool and tool.Name,
		skinId = if tool then d.skinOf(killer, tool.Name) else nil,
	}
	keepAppearance(victim.id, Participants.characterOf(victim))
	if not HighlightRules.beats(score, bestScore) then
		return
	end
	bestScore = score
	token += 1
	log(
		string.format(
			"record : %s sur %s, %.1f points (%d kill(s) enchaînés)",
			killer.name,
			victim.name,
			score :: number,
			#chain
		)
	)
	local record: Record = { token = token, chain = chain, dropped = dropped, killer = killer }
	freezing = record
	task.delay(HighlightRules.POST_ROLL, freeze, record)
end

-- ── Fin de manche ──────────────────────────────────────────────────────────

-- Cette méthode permet de rendre le clip retenu de la manche lorsqu'elle se termine (nil sans kill valide) et de publier
-- ses figurants dans ReplicatedStorage pour la lecture des clients ; un record encore en cours de figeage est fini sur
-- place (le kill de la dernière seconde est dans le clip).
function HighlightService.take(): HighlightClipRules.Clip?
	if freezing then
		freezeNow(freezing)
		freezing = nil
	end
	token += 1
	local retained = clip
	if not retained then
		return nil
	end
	if published then
		published:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = ACTORS_FOLDER
	folder.Parent = ReplicatedStorage
	published = folder
	-- Un figurant par frame (#607) : la fin de manche détruit déjà tous les personnages dans cette frame. Les apparences
	-- sont déplacées, pas copiées (plus rien ne les lit avant reset) ; le client attend chacune (HighlightPlayer,
	-- WaitForChild) et ne lit le clip qu'à la fin de la bannière, bien après les quelques frames de la publication.
	local source = appearanceFolder()
	-- Copies du dernier record pas encore faites : faites ici, avant que la fin de manche ne détruise les personnages
	local copiesLeft = true
	while copiesLeft do
		copiesLeft = copyNext()
	end
	-- Figurant sans apparence (personnage retiré avant sa copie) : retiré du clip, le client ne l'attend pas
	local actors = {}
	local ids = {}
	for _, actor in retained.actors do
		if source:FindFirstChild(tostring(actor.id)) then
			table.insert(actors, actor)
			table.insert(ids, actor.id)
		end
	end
	retained.actors = actors
	task.spawn(function()
		for _, id in ids do
			if published ~= folder then
				return
			end
			local model = source:FindFirstChild(tostring(id))
			if model then
				model.Parent = folder
				task.wait()
			end
		end
	end)
	return retained
end

-- Cette méthode permet d'oublier la manche (pistes, tirs, kills, record, clip, apparences, figurants publiés, demandes
-- en attente) lorsque le serveur repasse à idle.
function HighlightService.reset()
	token += 1
	table.clear(tracks)
	table.clear(shots)
	table.clear(equips)
	table.clear(kills)
	table.clear(metas)
	table.clear(streaks)
	table.clear(flicks)
	table.clear(pending)
	table.clear(copyQueue)
	table.clear(cameras)
	freezing = nil
	bestScore = nil
	clip = nil
	if appearances then
		appearances:ClearAllChildren()
	end
	if published then
		published:Destroy()
		published = nil
	end
end

-- Cette méthode permet de brancher un observateur des tirs, armes, kills et morts lorsque l'enregistreur de partie
-- démarre (#582) ; nil le retire.
function HighlightService.setObserver(value: Observer?)
	observer = value
end

-- Cette méthode permet de brancher le clip de la partie lorsque le serveur démarre (sauf entraînement : `enabled` faux,
-- aucune piste ni notation).
function HighlightService.init(dependencies: Deps)
	deps = dependencies
	dependencies.povRemote.OnServerEvent:Connect(function(player, id, text)
		if not CheatLog.admit(player, dependencies.povRemote.Name, id, text) then
			return
		end
		onPovReceived(player, id, text)
	end)
	Players.PlayerRemoving:Connect(function(player)
		local current = pending[player]
		if current then
			pending[player] = nil
			current.done(nil)
		end
	end)
end

return HighlightService
