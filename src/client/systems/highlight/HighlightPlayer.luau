-- Lecture du clip de la partie (#499) : après la bannière de résultat, la meilleure action de la manche est rejouée une
-- fois, sans possibilité de passer, dans la vraie map. Les personnages réels sont déjà détruits : des figurants (clones
-- de l'apparence gardée par le serveur, ReplicatedStorage.HighlightActors) suivent les positions enregistrées, avec
-- leur arme 3P (tenue posée par WeaponThirdPersonView, tag conservé) et leur animation de déplacement
-- (CharacterAnimator). La caméra est scriptée sur la prise du tireur (HighlightClipRules : POV recalé par le serveur),
-- avec le viewmodel de son arme et de son skin (changements d'arme rejoués avec la piste Equip), ses tirs (piste Shoot
-- et ses sons) ; les tirs des figurants sont
-- entendus en 3D, les victimes tombent en ragdoll (DeathRagdoll), chaque kill du tireur s'inscrit au kill feed (#534,
-- même rendu qu'en partie, sous la bande du haut). Un clip de plusieurs kills est une suite de plans (temps morts coupés,
-- HighlightClipRules.montage) : à chaque coupe, bref passage au noir sous l'interface, et plus rien du plan précédent
-- (corps, rayons, sons, pistes du viewmodel : enterSegment). Tout est détruit à la fin (figurants, viewmodel, sons, corps,
-- interface, liaison de rendu).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local CameraConfig = require(ReplicatedStorage.Shared.CameraConfig)
local CharacterAnimator = require(ReplicatedStorage.Shared.CharacterAnimator)
local HighlightClipRules = require(ReplicatedStorage.Shared.HighlightClipRules)
local MapSelection = require(ReplicatedStorage.Shared.MapSelection)
local PerfMarkers = require(ReplicatedStorage.Shared.PerfMarkers)
local ShotSoundRules = require(ReplicatedStorage.Shared.ShotSoundRules)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local WeaponConfig = require(ReplicatedStorage.Shared.WeaponConfig)
local WeaponThirdPerson = require(ReplicatedStorage.Shared.WeaponThirdPerson)
local AnimationSoundSystem = require(script.Parent.Parent.weapon.AnimationSoundSystem)
local ViewmodelClone = require(script.Parent.Parent.weapon.ViewmodelClone)
local DeathRagdoll = require(script.Parent.Parent.game.DeathRagdoll)
local ShotEffects = require(script.Parent.Parent.weapon.ShotEffects)
local SoundChannels = require(script.Parent.Parent.settings.SoundChannels)
local Locale = require(ReplicatedStorage.Shared.Locale)
local KillFeed = require(script.Parent.Parent.Parent.ui.KillFeed)
local UIKit = require(script.Parent.Parent.Parent.ui.UIKit)
local PodiumRules = require(script.Parent.Parent.Parent.ui.PodiumRules)
local RoundEndRules = require(script.Parent.Parent.Parent.ui.RoundEndRules)

local C = UITheme.Colors
local PC = UITheme.Podium.Colors
local PF = UITheme.Podium.Fonts

local HighlightPlayer = {}

-- Après la caméra FPS et le viewmodel du jeu (inactifs : personnage détruit)
local BIND_NAME = "HighlightReplay"
local ACTORS_FOLDER = "HighlightActors"
local ACTORS_WAIT = 3 -- s d'attente des figurants publiés par le serveur
local FADE = 0.3 -- s de fondu au noir à l'entrée et à la sortie
local CUT_FADE = 0.1 -- s de passage au noir de chaque côté d'une coupe entre deux kills
-- Une victime reste couchée (ragdoll) au moins ce temps (s) avant que sa piste puisse la remontrer (réapparition)
local DOWN_TIME = 1.5
-- Recul maximal (s) sur la piste d'une victime morte dans un trou de sa piste, pour y poser son corps
local LAST_ROW_WINDOW = 1
-- Vitesse verticale (studs/s) au-delà de laquelle un figurant est en l'air (saut, surf) pour son animation
local AIR_SPEED = 2
-- Interface du clip, charte Podium (maquette T-Meilleure-Action, px à 1080p) : bandes d'encre de 96 et 180 px ; pastille
-- « ● REPLAY » de 42 px à y 27, finie à 128 px du bord droit ; bandeau jaune de 1140 x 195 incliné, pied à x 0 ; légende
-- à x 60 : « MEILLEURE ACTION » (Oswald 24), puis BOT (Roboto 700 24), nom (Oswald 108), arme et victime (Oswald 600 30)
-- espacés de 21 px ; « PROCHAINE MAP » (Oswald 600 22 gris) et la map (Oswald 84) à 60 px du bord droit ; kill feed à
-- 36 px du bord droit, 24 px sous la bande du haut. Cotes verticales recalées sur les glyphes de la capture (la ligne
-- Roblox d'Oswald a plus de marge que le CSS, docs/ui.md)
local TOP_BAR = 96
local BOTTOM_BAR = 180
local REPLAY_RIGHT = 128
local REPLAY_TOP = 27
local REPLAY_HEIGHT = 42
local REPLAY_PAD = 18
local REPLAY_GAP = 12
local REPLAY_DOT = 12
local REPLAY_CSS = 21
local BANNER_WIDTH = 1140
local BANNER_HEIGHT = 195
local CAPTION_LEFT = 60
local BOTTOM_BAR_TEXT_TOP = 168
local TITLE_CSS = 24
local TITLE_HEIGHT = 35
-- Bas de la ligne du nom à 3 px du bas de l'écran : la ligne Roblox d'Oswald 108 garde ~26 px sous le pied des
-- lettres (pied du nom à y 1040 comme la maquette)
local NAME_ROW_BOTTOM = 3
local NAME_HEIGHT = 160
local NAME_GAP = 21
local KICKER_CSS = 24
local KICKER_DROP = 24 -- remontée du pied de BOT jusqu'à celui du nom
local NAME_CSS = 108
local DETAIL_CSS = 30
local DETAIL_DROP = 22
local NEXT_RIGHT = 60
local NEXT_TOP_FROM_BOTTOM = 152
local NEXT_TITLE_CSS = 22
local NEXT_TITLE_HEIGHT = 32
local NEXT_NAME_CSS = 84
local NEXT_NAME_HEIGHT = 122
local NEXT_NAME_LIFT = 18
local FEED_MARGIN_RIGHT = 36
local FEED_MARGIN_TOP = 24

type Actor = {
	id: number,
	model: Model,
	root: BasePart,
	rows: { HighlightClipRules.Row },
	parts: { BasePart },
	decals: { Decal },
	animator: any?, -- CharacterAnimator
	visible: boolean,
	downAt: number?, -- instant de sa mort dans le clip (temps réel, HighlightClipRules.sourceTime : coupes comprises)
	lastPos: Vector3?,
	velocity: Vector3, -- vitesse sur sa piste à la dernière image (élan donné à son ragdoll)
}

-- Viewmodel d'une arme du tireur (préparé au début du clip, caché tant qu'elle n'est pas en main)
type Held = ViewmodelClone.Held

type Session = {
	clip: HighlightClipRules.Clip,
	pov: { HighlightClipRules.Row },
	actors: { [number]: Actor },
	folder: Folder,
	gui: ScreenGui,
	fade: Frame,
	cutVeil: Frame,
	povRanges: { HighlightClipRules.RowRange },
	actorRanges: { HighlightClipRules.RowRange },
	segment: number, -- plan joué
	bodies: number, -- victimes vues tomber
	feed: KillFeed.Feed,
	equips: { HighlightClipRules.Equip },
	nextEquip: number,
	held: { [string]: Held }, -- par outil et skin
	viewmodel: Held?, -- arme en main (nil : mains vides)
	conns: { RBXScriptConnection },
	sounds: { Instance },
	elapsed: number,
	nextShot: number,
	nextKill: number,
	swing: number,
	onDone: () -> (),
	finished: boolean,
}

local current: Session? = nil

-- Cette méthode permet d'écrire une ligne préfixée dans la sortie de Studio lorsque la lecture avance (rien en jeu publié).
local function log(text: string)
	if RunService:IsStudio() then
		print("[Highlight] " .. text)
	end
end
local sample = table.create(6, 0) -- ligne interpolée de la caméra (réutilisée chaque image)
local actorSample = table.create(4, 0)

-- Cette méthode permet de nommer le viewmodel d'une arme du tireur (outil et skin) lorsqu'il est préparé ou sorti.
local function heldKey(equip: HighlightClipRules.Equip): string
	return (equip.tool or "") .. "|" .. (equip.skinId or "")
end

-- Cette méthode permet de mettre une arme en main du tireur lorsque le clip y arrive : l'arme précédente est rangée
-- (pistes coupées, cachée), la nouvelle montrée avec sa boucle Idle et, pour un changement en cours de clip (`animate`),
-- sa piste Equip et ses sons, comme en jeu (ViewmodelSystem) ; mains vides si l'arme n'a pas de viewmodel.
local function equipHeld(session: Session, equip: HighlightClipRules.Equip, animate: boolean)
	local held = session.held[heldKey(equip)]
	if held == session.viewmodel then
		return
	end
	local previous = session.viewmodel
	if previous then
		for _, track in previous.tracks do
			track:Stop(0)
		end
		ViewmodelClone.setVisible(previous, false)
	end
	session.viewmodel = held
	session.swing = 0
	if not held then
		return
	end
	ViewmodelClone.setVisible(held, true)
	local idle = held.tracks.Idle
	if idle then
		idle:Play(0)
	end
	local equipTrack = held.tracks.Equip
	if animate and equipTrack then
		equipTrack.Looped = false
		equipTrack:Play(0)
		local cfg = WeaponConfig.Weapons[held.weapon]
		local sounds = cfg and cfg.AnimationSounds and cfg.AnimationSounds.Equip or {}
		for _, conn in AnimationSoundSystem.connectSoundMarkers(equipTrack, held.model, sounds) do
			table.insert(session.conns, conn)
		end
	end
end

-- Cette méthode permet de jouer le tir (ou le coup de couteau) du tireur dans le viewmodel lorsque le clip y arrive :
-- piste Shoot et ses sons à marqueurs (WeaponConfig.AnimationSounds), comme en jeu ; un coup de couteau qui tue sonne
-- « Shoot_human », sinon « Shoot_void ».
local function playOwnShot(session: Session, lethal: boolean)
	local held = session.viewmodel
	if not held then
		return
	end
	local model = held.model
	local cfg = WeaponConfig.Weapons[held.weapon]
	local name = "Shoot"
	if cfg and cfg.IsMelee and cfg.ShootAnimations and #cfg.ShootAnimations > 0 then
		session.swing = session.swing % #cfg.ShootAnimations + 1
		name = cfg.ShootAnimations[session.swing]
	end
	local track = held.tracks[name]
	if not track then
		return
	end
	track.Looped = false
	track:Stop(0)
	track:Play(if cfg then cfg.AttackFadeTime else nil)
	local sounds = cfg and cfg.AnimationSounds and cfg.AnimationSounds[name] or {}
	for _, conn in AnimationSoundSystem.connectSoundMarkers(track, model, sounds) do
		table.insert(session.conns, conn)
	end
	if cfg and cfg.IsMelee then
		local conn = AnimationSoundSystem.connectSoundMarker(
			track,
			model,
			"Stab Sound",
			if lethal then "Shoot_human" else "Shoot_void"
		)
		if conn then
			table.insert(session.conns, conn)
		end
	end
end

-- Cette méthode permet de faire entendre en 3D le tir d'un figurant lorsque le clip y arrive : copie du son de tir de
-- son arme 3P, jouée sur la poignée (le figurant vit jusqu'à la fin du clip).
local function playActorShot(session: Session, actor: Actor)
	local gun = actor.model:FindFirstChild(WeaponThirdPerson.MODEL_NAME)
	local handle = gun and gun:FindFirstChild("Handle")
	local template = handle and handle:FindFirstChild(ShotSoundRules.DEFAULT.Sound)
	if not (template and template:IsA("Sound")) then
		return
	end
	local sound = template:Clone()
	SoundChannels.weapon(sound)
	sound.Looped = false
	sound.Parent = handle
	sound:Play()
	table.insert(session.sounds, sound)
end

-- Cette méthode permet de montrer ou cacher un figurant lorsqu'il entre dans sa piste ou en sort (mort, réapparition).
local function setVisible(actor: Actor, visible: boolean)
	if actor.visible == visible then
		return
	end
	actor.visible = visible
	-- L'arme 3P est remise visible à chaque image par WeaponThirdPersonView : cet attribut la lui fait cacher
	actor.model:SetAttribute(WeaponThirdPerson.HIDDEN_ATTR, not visible)
	local modifier = if visible then 0 else 1
	for _, part in actor.parts do
		part.LocalTransparencyModifier = modifier
	end
	for _, decal in actor.decals do
		decal.Transparency = modifier
	end
end

-- Cette méthode permet de créer le figurant d'un participant lorsque le clip se prépare : clone de son apparence publiée
-- par le serveur, posé hors champ et caché jusqu'à sa première position ; nil sans apparence ou piste lisible.
local function buildActor(session: Session, source: Instance, entry: { id: number, track: string }): Actor?
	local template = source:FindFirstChild(tostring(entry.id))
	local rows = HighlightClipRules.decodeSeries(
		entry.track,
		HighlightClipRules.ACTOR_SCALES,
		HighlightClipRules.ACTOR_HZ * (HighlightClipRules.MAX_DURATION + 2)
	)
	if not (template and template:IsA("Model")) or not rows then
		return nil
	end
	local model = template:Clone()
	local root = model:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		model:Destroy()
		return nil
	end
	local parts, decals = {}, {}
	for _, inst in model:GetDescendants() do
		if inst:IsA("BasePart") then
			table.insert(parts, inst)
		elseif inst:IsA("Decal") then
			table.insert(decals, inst)
		end
	end
	model.Parent = session.folder
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local actor: Actor = {
		id = entry.id,
		model = model,
		root = root,
		rows = rows,
		parts = parts,
		decals = decals,
		animator = if humanoid then CharacterAnimator.new(humanoid) else nil,
		visible = true,
		velocity = Vector3.zero,
	}
	setVisible(actor, false)
	return actor
end

-- Cette méthode permet de placer chaque figurant à l'instant t du clip lorsqu'une image est rendue : position et cap
-- interpolés dans le plan joué, animation de déplacement d'après sa vitesse, caché hors de sa piste et pendant sa mort.
local function placeActors(session: Session, t: number, dt: number)
	local segment = session.clip.segments[session.segment]
	local range = session.actorRanges[session.segment]
	local now = segment.from + (t - segment.at)
	for _, actor in session.actors do
		local present = HighlightClipRules.sampleRows(
			actor.rows,
			HighlightClipRules.ACTOR_HZ,
			t - segment.at,
			actorSample,
			4,
			range
		)
		local down = actor.downAt ~= nil and now >= actor.downAt and now < actor.downAt + DOWN_TIME
		if not present or down then
			setVisible(actor, false)
			actor.lastPos = nil
			continue
		end
		local pos = Vector3.new(actorSample[1], actorSample[2], actorSample[3])
		actor.root.CFrame = CFrame.new(pos) * CFrame.Angles(0, actorSample[4], 0)
		local reborn = not actor.visible
		setVisible(actor, true)
		if reborn and actor.downAt and now >= actor.downAt then
			-- Réapparu dans le clip : le ragdoll a masqué ses pièces, montrées de nouveau par setVisible
			actor.downAt = nil
		end
		local velocity = if actor.lastPos and dt > 0 then (pos - actor.lastPos) / dt else Vector3.zero
		actor.lastPos = pos
		actor.velocity = velocity
		if actor.animator then
			local airborne = math.abs(velocity.Y) > AIR_SPEED
			actor.animator:update({
				onGround = not airborne,
				crouching = false,
				surfing = false,
				speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude,
				verticalSpeed = velocity.Y,
			})
		end
	end
end

-- Cette méthode permet de poser un figurant caché sur sa dernière position connue avant t (au plus LAST_ROW_WINDOW s
-- plus tôt, dans le plan joué) lorsqu'il meurt dans un trou de sa piste ; il redevient visible, sinon rien ne change.
local function placeAtLastRow(session: Session, actor: Actor, t: number)
	if actor.downAt then
		return
	end
	local hz = HighlightClipRules.ACTOR_HZ
	local range = session.actorRanges[session.segment]
	local rel = t - session.clip.segments[session.segment].at
	local final = math.min(range.first + range.count - 1, #actor.rows)
	local last = math.clamp(range.first + math.floor(rel * hz), range.first, math.max(final, range.first))
	for i = last, math.max(range.first, last - math.ceil(LAST_ROW_WINDOW * hz)), -1 do
		local row = actor.rows[i]
		if row then
			actor.root.CFrame = CFrame.new(row[1], row[2], row[3]) * CFrame.Angles(0, row[4], 0)
			actor.velocity = Vector3.zero
			setVisible(actor, true)
			return
		end
	end
end

-- Cette méthode permet de couper net au plan suivant lorsque la lecture y arrive : corps, rayons, sons et pistes du
-- viewmodel du plan précédent retirés, figurants sans élan (ils ne glissent pas d'un plan à l'autre), tirs restés avant
-- la coupe oubliés. L'arme en main du nouveau plan est posée ensuite par sa première entrée (render).
local function enterSegment(session: Session, index: number)
	session.segment = index
	DeathRagdoll.clear()
	ShotEffects.clearTracers()
	for _, sound in session.sounds do
		sound:Destroy()
	end
	table.clear(session.sounds)
	for _, conn in session.conns do
		conn:Disconnect()
	end
	table.clear(session.conns)
	local held = session.viewmodel
	if held then
		for _, track in held.tracks do
			track:Stop(0)
		end
		for _, inst in held.model:GetDescendants() do
			if inst:IsA("Sound") then
				inst:Stop()
			end
		end
		local idle = held.tracks.Idle
		if idle then
			idle:Play(0)
		end
	end
	for _, actor in session.actors do
		actor.lastPos = nil
		actor.velocity = Vector3.zero
	end
	local shots = session.clip.shots
	local at = session.clip.segments[index].at
	while session.nextShot <= #shots and shots[session.nextShot].t < at do
		session.nextShot += 1
	end
end

-- Cette méthode permet de doser le passage au noir lorsqu'une image tombe près d'une coupe : 0 en plein plan, 1 sur la
-- coupe (aucun au début ni à la fin du clip, qui ont leur propre fondu).
local function cutDarkness(session: Session, t: number): number
	local segments = session.clip.segments
	local segment = segments[session.segment]
	local distance = math.huge
	if session.segment > 1 then
		distance = t - segment.at
	end
	if session.segment < #segments then
		distance = math.min(distance, segment.at + segment.duration - t)
	end
	return 1 - math.clamp(distance / CUT_FADE, 0, 1)
end

-- Cette méthode permet de détruire tout ce que le clip a créé (liaison de rendu, connexions, figurants et leurs
-- animateurs, viewmodel, sons, corps, interface) lorsqu'il se termine ou est interrompu.
local function cleanup(session: Session)
	RunService:UnbindFromRenderStep(BIND_NAME)
	for _, conn in session.conns do
		conn:Disconnect()
	end
	table.clear(session.conns)
	for _, actor in session.actors do
		if actor.animator then
			actor.animator:destroy()
		end
	end
	table.clear(session.actors)
	for _, sound in session.sounds do
		sound:Destroy()
	end
	table.clear(session.sounds)
	for _, held in session.held do
		for _, track in held.tracks do
			track:Stop(0)
		end
		held.model:Destroy()
	end
	table.clear(session.held)
	session.viewmodel = nil
	session.folder:Destroy()
	KillFeed.destroy(session.feed)
	session.gui:Destroy()
	DeathRagdoll.clear()
end

-- Cette méthode permet de terminer la lecture (une seule fois) lorsqu'elle arrive au bout ou que l'état du jeu la coupe :
-- tout est nettoyé, puis `onDone` enchaîne la suite (manche suivante).
local function finish(session: Session)
	if session.finished then
		return
	end
	session.finished = true
	if current == session then
		current = nil
	end
	log(
		string.format(
			"lecture finie à %.2f s sur %.2f s : %d kill(s) annoncé(s), %d au kill feed, %d corps tombé(s)",
			session.elapsed,
			session.clip.duration,
			#session.clip.kills,
			session.nextKill - 1,
			session.bodies
		)
	)
	cleanup(session)
	task.spawn(session.onDone)
end

-- Cette méthode permet de rendre une image du clip lorsqu'il tourne : caméra du tireur, viewmodel, figurants, tirs,
-- morts, fondus ; au bout de la durée, la lecture se termine.
local function render(session: Session, dt: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local clip = session.clip
	session.elapsed += dt
	local t = session.elapsed
	local index = HighlightClipRules.segmentAt(clip.segments, t)
	if index ~= session.segment then
		enterSegment(session, index)
	end
	local segment = clip.segments[index]
	if
		HighlightClipRules.sampleRows(
			session.pov,
			HighlightClipRules.POV_HZ,
			t - segment.at,
			sample,
			nil,
			session.povRanges[index]
		)
	then
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = CFrame.new(sample[1], sample[2] + sample[4], sample[3])
			* CFrame.Angles(0, math.rad(-sample[5]), 0)
			* CFrame.Angles(math.rad(sample[6]), 0, 0)
	end
	while session.nextEquip <= #session.equips and session.equips[session.nextEquip].t <= t do
		-- Arme en main au début d'un plan (ou changée avant la coupe) : posée sans piste Equip
		equipHeld(session, session.equips[session.nextEquip], session.equips[session.nextEquip].t > segment.at + 1e-6)
		session.nextEquip += 1
	end
	local held = session.viewmodel
	if held then
		held.model:PivotTo(camera.CFrame * held.offset)
	end
	placeActors(session, t, dt)
	while session.nextShot <= #clip.shots and clip.shots[session.nextShot].t <= t do
		local shot = clip.shots[session.nextShot]
		session.nextShot += 1
		local dir = if typeof(shot.dir) == "Vector3" then shot.dir else nil
		if shot.id == clip.killerId then
			local lethal = false
			for _, kill in clip.kills do
				if kill.t >= shot.t and kill.t - shot.t < 0.5 then
					lethal = true
				end
			end
			playOwnShot(session, lethal)
			if dir then
				local model = if session.viewmodel then session.viewmodel.model else nil
				ShotEffects.playReplay(model, camera.CFrame.Position, dir, { session.folder, camera })
			end
		else
			local actor = session.actors[shot.id]
			if actor and actor.visible then
				playActorShot(session, actor)
				if dir then
					local gun = actor.model:FindFirstChild(WeaponThirdPerson.MODEL_NAME)
					local eye = actor.root.Position + Vector3.new(0, HighlightClipRules.DEFAULT_EYE, 0)
					ShotEffects.playReplay(gun, eye, dir, { session.folder, camera }, camera.CFrame.Position)
				end
			end
		end
	end
	while session.nextKill <= #clip.kills and clip.kills[session.nextKill].t <= t do
		local kill = clip.kills[session.nextKill]
		session.nextKill += 1
		KillFeed.push(session.feed, HighlightClipRules.killFeedLine(clip, kill))
		-- Image si longue qu'elle a sauté la coupe : la ligne du kill feed reste, pas le corps d'un plan déjà fini
		local actor = if kill.t >= segment.at then session.actors[kill.victimId] else nil
		local wasVisible = actor ~= nil and actor.visible
		if actor and not actor.visible then
			-- Piste trouée à l'instant de la mort : le corps tombe de la dernière position connue juste avant
			placeAtLastRow(session, actor, kill.t)
		end
		local fell = actor ~= nil and actor.visible
		if actor and fell then
			local weapon = if type(kill.weapon) == "string" then kill.weapon else clip.weapon
			DeathRagdoll.spawn(actor.model, kill.direction, weapon, kill.headshot, actor.velocity)
			setVisible(actor, false)
			actor.downAt = HighlightClipRules.sourceTime(clip.segments, kill.t)
			session.bodies += 1
		end
		log(
			string.format(
				"kill %d/%d à %.2f s (plan %d) : victime %d, figurant %s, %s",
				session.nextKill - 1,
				#clip.kills,
				kill.t,
				index,
				kill.victimId,
				if actor then "présent" else "absent",
				if wasVisible then "visible" elseif fell then "repris" else "sans corps"
			)
		)
	end
	local remaining = clip.duration - t
	session.fade.BackgroundTransparency = math.clamp(math.min(t, remaining) / FADE, 0, 1)
	session.cutVeil.BackgroundTransparency = 1 - cutDarkness(session, t)
	if t >= clip.duration then
		finish(session)
	end
end

-- Cette méthode permet de construire l'interface du clip lorsqu'il démarre, charte Podium (maquette T-Meilleure-Action,
-- cotes 1080p) : bandes d'encre de 96 px en haut et 180 px en bas, pastille rouge « ● REPLAY » dans la bande du haut,
-- bandeau jaune incliné en bas à gauche (« MEILLEURE ACTION », BOT, nom du tireur, arme et victime), map du round
-- suivant à droite (#721), kill feed vide sous la bande du haut, voile de fondu (noir d'abord) et voile des coupes, sous
-- toute l'interface (seule la vue du jeu passe au noir entre deux kills).
local function buildGui(clip: HighlightClipRules.Clip): (ScreenGui, Frame, Frame, KillFeed.Feed)
	local gui = UIKit.create("ScreenGui", {
		Name = "HighlightClip",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 40,
	}) :: ScreenGui
	local cutVeil = UIKit.frame({
		Name = "CutVeil",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.Black,
		BackgroundTransparency = 1,
		ZIndex = 0,
		Parent = gui,
	})
	local root = UIKit.podiumRoot(gui)
	UIKit.frame({
		Name = "TopBar",
		BackgroundColor3 = PC.Ink,
		Size = UDim2.new(1, 0, 0, TOP_BAR),
		Parent = root,
	})
	UIKit.frame({
		Name = "BottomBar",
		BackgroundColor3 = PC.Ink,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, BOTTOM_BAR),
		Parent = root,
	})
	-- Pastille « ● REPLAY » (rouge Éliminé), dans la bande du haut
	local replay = UIKit.slant({
		Name = "Replay",
		Color = PC.Eliminated,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -REPLAY_RIGHT, 0, REPLAY_TOP),
		Size = UDim2.fromOffset(2 * REPLAY_PAD, REPLAY_HEIGHT),
		ZIndex = 2,
		Parent = root,
	})
	local replayContent = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, REPLAY_HEIGHT),
		ZIndex = 3,
		Parent = replay,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, REPLAY_GAP),
		Parent = replayContent,
	})
	local dot = UIKit.frame({
		Name = "Dot",
		BackgroundColor3 = PC.Text,
		Size = UDim2.fromOffset(REPLAY_DOT, REPLAY_DOT),
		LayoutOrder = 1,
		ZIndex = 3,
		Parent = replayContent,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = dot })
	local replayLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = REPLAY_CSS,
		kind = "display",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, REPLAY_HEIGHT),
		LayoutOrder = 2,
		ZIndex = 3,
		Parent = replayContent,
	})
	Locale.apply(replayLabel, "REPLAY")
	UIKit.fitWidth(replay, replayContent, 2 * REPLAY_PAD)

	-- Bandeau jaune incliné en bas à gauche (pied à x 0), légende d'encre posée dessus
	local banner = UIKit.frame({
		Name = "Banner",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, BANNER_HEIGHT),
		ZIndex = 2,
		Parent = root,
	})
	UIKit.tiltedBand(banner, {
		name = "Slab",
		left = 0,
		width = BANNER_WIDTH,
		angle = UITheme.Podium.Skew,
		color = PC.Signal,
		zIndex = 2,
	})
	local victims = {}
	local killerIsBot = false
	for _, kill in clip.kills do
		local line = HighlightClipRules.killFeedLine(clip, kill)
		killerIsBot = line.killerIsBot
		table.insert(victims, { name = line.victim, isBot = line.victimIsBot })
	end
	local caption = RoundEndRules.caption(clip.killerName, killerIsBot, clip.weapon, victims)
	local title = UIKit.podiumText({
		Name = "Title",
		Text = "",
		css = TITLE_CSS,
		kind = "display",
		TextColor3 = PC.Ink,
		Position = UDim2.new(0, CAPTION_LEFT, 1, -BOTTOM_BAR_TEXT_TOP),
		Size = UDim2.fromOffset(BANNER_WIDTH, TITLE_HEIGHT),
		ZIndex = 4,
		Parent = root,
	})
	Locale.apply(title, "MEILLEURE ACTION")
	-- Ligne du nom : BOT, nom (Oswald 108) puis arme et victime, alignés sur le pied des lettres
	local nameRow = UIKit.frame({
		Name = "NameRow",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, CAPTION_LEFT, 1, -NAME_ROW_BOTTOM),
		Size = UDim2.fromOffset(BANNER_WIDTH, NAME_HEIGHT),
		ZIndex = 4,
		Parent = root,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, NAME_GAP),
		Parent = nameRow,
	})
	local parts = {
		{
			name = "Kicker",
			text = caption.kicker,
			css = KICKER_CSS,
			kind = "body",
			font = PF.BodyBold,
			drop = KICKER_DROP,
		},
		{ name = "Killer", text = caption.name, css = NAME_CSS, kind = "display", font = PF.Display, drop = 0 },
		{ name = "Detail", text = "", css = DETAIL_CSS, kind = "display", font = PF.DisplaySemi, drop = DETAIL_DROP },
	}
	for order, part in parts do
		if part.text == nil then
			continue
		end
		local height = PodiumRules.lineHeight(part.css, part.kind :: any)
		-- Cadre à la hauteur du texte, remonté de `drop` px pour poser son pied sur celui du nom
		local holder = UIKit.frame({
			Name = part.name,
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(0, height + part.drop),
			LayoutOrder = order,
			ZIndex = 4,
			Parent = nameRow,
		})
		-- Nom du tueur (x 1,57) : lettres en image au-delà de 100 px (#803)
		local makeText: ({ [string]: any }) -> TextLabel = if part.name == "Killer"
			then UIKit.podiumTitle
			else UIKit.podiumText
		local label = makeText({
			Name = "Text",
			Text = part.text,
			css = part.css,
			kind = part.kind,
			FontFace = part.font,
			TextColor3 = PC.Ink,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, height),
			ZIndex = 4,
			Parent = holder,
		})
		if part.name == "Detail" then
			Locale.apply(label, caption.detail, caption.detailArgs)
		end
		UIKit.fitWidth(holder, label, 0)
	end
	-- Map du round suivant (#721 : gagnante du vote), à droite dans la bande du bas
	local nextName = MapSelection.nextName()
	if nextName then
		local nextLabel = UIKit.podiumText({
			Name = "NextTitle",
			Text = "",
			css = NEXT_TITLE_CSS,
			kind = "display",
			FontFace = PF.DisplaySemi,
			TextColor3 = PC.Text2,
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -NEXT_RIGHT, 1, -NEXT_TOP_FROM_BOTTOM),
			Size = UDim2.fromOffset(600, NEXT_TITLE_HEIGHT),
			ZIndex = 4,
			Parent = root,
		})
		Locale.apply(nextLabel, "PROCHAINE MAP")
		UIKit.podiumTitle({
			Name = "NextMap",
			Text = string.upper(nextName),
			css = NEXT_NAME_CSS,
			kind = "display",
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0),
			-- Remonté de NEXT_NAME_LIFT : marge de la ligne Roblox au-dessus des capitales (mesuré)
			Position = UDim2.new(1, -NEXT_RIGHT, 1, -NEXT_TOP_FROM_BOTTOM + NEXT_TITLE_HEIGHT - NEXT_NAME_LIFT),
			Size = UDim2.fromOffset(800, NEXT_NAME_HEIGHT),
			ZIndex = 4,
			Parent = root,
		})
	end
	local feed = KillFeed.mount(
		UIKit.scaledRoot(gui, true, true),
		UDim2.new(1, -FEED_MARGIN_RIGHT, 0, TOP_BAR + FEED_MARGIN_TOP),
		true
	)
	local fade = UIKit.frame({
		Name = "Fade",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.Black,
		BackgroundTransparency = 0,
		ZIndex = 10,
		Parent = gui,
	})
	return gui, fade, cutVeil, feed
end

-- Cette méthode permet de savoir si un clip est en cours de lecture lorsque l'état du jeu change.
function HighlightPlayer.isPlaying(): boolean
	return current ~= nil
end

-- Cette méthode permet d'interrompre la lecture en cours lorsque le joueur quitte la phase de résultat (rien sinon) ;
-- `onDone` n'est pas appelé deux fois.
function HighlightPlayer.stop()
	local session = current
	if session then
		session.onDone = function() end
		finish(session)
	end
end

-- Cette méthode permet de rejouer le clip de la partie lorsque la bannière de résultat se ferme ; `onDone` est appelé
-- une fois la lecture finie (ou impossible : clip illisible), après le nettoyage. Sans possibilité de passer.
function HighlightPlayer.play(clip: HighlightClipRules.Clip, onDone: () -> ())
	HighlightPlayer.stop()
	local pov = HighlightClipRules.decodeSeries(
		clip.pov,
		HighlightClipRules.POV_SCALES,
		HighlightClipRules.POV_HZ * (HighlightClipRules.MAX_DURATION + 2)
	)
	local camera = workspace.CurrentCamera
	local player = Players.LocalPlayer
	local playerGui = player and player:FindFirstChildOfClass("PlayerGui")
	if not pov or #pov < 2 or not camera or not playerGui then
		log("clip illisible : lecture sautée")
		task.spawn(onDone)
		return
	end
	local gui, fade, cutVeil, feed = buildGui(clip)
	gui.Parent = playerGui
	local folder = Instance.new("Folder")
	folder.Name = "HighlightReplay"
	folder.Parent = workspace
	local session: Session = {
		clip = clip,
		pov = pov,
		actors = {},
		folder = folder,
		gui = gui,
		fade = fade,
		cutVeil = cutVeil,
		povRanges = HighlightClipRules.rowRanges(clip.segments, HighlightClipRules.POV_HZ),
		actorRanges = HighlightClipRules.rowRanges(clip.segments, HighlightClipRules.ACTOR_HZ),
		segment = 1,
		bodies = 0,
		feed = feed,
		equips = HighlightClipRules.equipTimeline(clip),
		nextEquip = 1,
		held = {},
		viewmodel = nil,
		conns = {},
		sounds = {},
		elapsed = 0,
		nextShot = 1,
		nextKill = 1,
		swing = 0,
		onDone = onDone,
		finished = false,
	}
	current = session
	table.sort(clip.shots, function(a, b)
		return a.t < b.t
	end)
	table.sort(clip.kills, function(a, b)
		return a.t < b.t
	end)
	-- Filet : la lecture se termine même si le rendu s'arrête (fenêtre en arrière-plan)
	task.delay(clip.duration + HighlightClipRules.CLIP_MARGIN + 2, finish, session)
	task.spawn(function()
		-- Figurants publiés par le serveur avec le résultat (dossier répliqué)
		local source = ReplicatedStorage:WaitForChild(ACTORS_FOLDER, ACTORS_WAIT)
		if session.finished then
			return
		end
		if source then
			for _, entry in clip.actors do
				local actor = if source:WaitForChild(tostring(entry.id), ACTORS_WAIT)
					then buildActor(session, source, entry)
					else nil
				if session.finished then
					return
				end
				if actor then
					session.actors[entry.id] = actor
				end
			end
		end
		camera.CameraType = Enum.CameraType.Scriptable
		camera.FieldOfView = CameraConfig.DEFAULT_FOV
		-- Toutes les armes du clip préparées d'avance : un changement d'arme ne clone rien pendant la lecture
		local weapons = {}
		for _, equip in session.equips do
			local key = heldKey(equip)
			if equip.tool and not session.held[key] then
				local held = ViewmodelClone.build(camera, equip.tool, equip.skinId)
				if held then
					session.held[key] = held
					table.insert(weapons, held.model.Name)
				end
			end
		end
		local built = 0
		for _ in session.actors do
			built += 1
		end
		log(
			string.format(
				"lecture : %s, %.1f s en %d plan(s), %d kill(s) annoncé(s), %d/%d figurant(s), viewmodel(s) %s, %d entrée(s) d'arme, POV %s",
				clip.killerName,
				clip.duration,
				#clip.segments,
				#clip.kills,
				built,
				#clip.actors,
				if #weapons > 0 then table.concat(weapons, ", ") else "aucun",
				#session.equips - 1,
				if clip.degraded then "serveur (au moins en partie)" else "du client"
			)
		)
		render(session, 0)
		RunService:BindToRenderStep(
			BIND_NAME,
			Enum.RenderPriority.Camera.Value + 3,
			PerfMarkers.wrap("clip de la partie", function(dt: number)
				render(session, dt)
			end)
		)
	end)
end

return HighlightPlayer
