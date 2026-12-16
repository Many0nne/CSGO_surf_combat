-- Murmures de l'Inspect (#694, MIASMA) : nouvelle API audio, un AudioPlayer par occurrence relié à la sortie du joueur
-- (2D), volume réglé à chaque image par l'enveloppe d'InspectWhisperRules × volume du canal armes (réglages). Chaque
-- occurrence part sur son marqueur de la piste Inspect (la première à l'appui) et s'éteint sur le sien, sans Stop() sec :
-- le lecteur n'est arrêté et détruit qu'une fois l'extinction finie. Une Inspect interrompue (attaque, changement
-- d'arme, mort) éteint ses murmures en CUT_FADE.
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local InspectWhisperRules = require(ReplicatedStorage.Shared.InspectWhisperRules)
local SoundChannels = require(script.Parent.Parent.settings.SoundChannels)

local InspectWhispers = {}

type Voice = {
	schedule: InspectWhisperRules.Schedule,
	occurrence: InspectWhisperRules.Occurrence,
	player: AudioPlayer?,
	startedAt: number?,
	fadeAt: number?,
	cutAt: number?,
}

local voices: { Voice } = {}
local folder: Folder? = nil
local output: AudioDeviceOutput? = nil
local heartbeat: RBXScriptConnection? = nil
local preloaded: { [string]: boolean } = {}

-- Cette méthode permet de créer, une fois, le dossier local des lecteurs et la sortie audio du joueur (2D).
local function ensureOutput(): (Folder, AudioDeviceOutput)
	if folder and output and folder.Parent then
		return folder, output
	end
	local f = Instance.new("Folder")
	f.Name = "InspectWhispers"
	f.Parent = SoundService
	local o = Instance.new("AudioDeviceOutput")
	o.Parent = f
	folder, output = f, o
	return f, o
end

-- Cette méthode permet de détruire le lecteur d'une occurrence lorsque son extinction est finie.
local function release(voice: Voice)
	local player = voice.player
	if player then
		player:Stop()
		player:Destroy()
		voice.player = nil
	end
end

-- Cette méthode permet de mettre à jour le volume de chaque occurrence en cours (enveloppe × canal armes) à chaque
-- image, et de retirer celles qui sont éteintes.
local function step()
	local now = os.clock()
	local channel = SoundChannels.weaponVolume()
	for i = #voices, 1, -1 do
		local v = voices[i]
		if v.startedAt and v.player then
			local o = v.occurrence
			local sinceFade = if v.fadeAt then now - v.fadeAt else nil
			local sinceCut = if v.cutAt then now - v.cutAt else nil
			if InspectWhisperRules.finished(v.schedule, sinceFade, o.fade, sinceCut) then
				release(v)
				table.remove(voices, i)
			else
				local a = InspectWhisperRules.amplitude(v.schedule, o.gainDb, now - v.startedAt, sinceFade, o.fade)
				v.player.Volume = a * InspectWhisperRules.cutFactor(v.schedule, sinceCut) * channel
			end
		elseif v.cutAt then
			table.remove(voices, i) -- coupée avant d'avoir commencé
		end
	end
	if #voices == 0 and heartbeat then
		heartbeat:Disconnect()
		heartbeat = nil
	end
end

-- Cette méthode permet de lancer une occurrence (lecteur relié à la sortie, à partir de fileOffset) lorsque son
-- marqueur est atteint.
local function begin(voice: Voice)
	if voice.startedAt or voice.cutAt then
		return
	end
	local f, o = ensureOutput()
	local player = Instance.new("AudioPlayer")
	player.Asset = voice.schedule.asset
	player.Volume = 0
	player.Parent = f
	local wire = Instance.new("Wire")
	wire.SourceInstance = player
	wire.TargetInstance = o
	wire.Parent = player
	player.TimePosition = voice.schedule.fileOffset
	player:Play()
	voice.player = player
	voice.startedAt = os.clock()
end

-- Cette méthode permet de charger le son des murmures d'une arme lorsqu'elle est équipée, pour que la première
-- Inspect parte à l'heure ; sans effet si l'arme n'a pas de murmures.
function InspectWhispers.prepare(weaponName: string)
	local schedule = InspectWhisperRules.SCHEDULES[weaponName]
	if not schedule or preloaded[schedule.asset] then
		return
	end
	preloaded[schedule.asset] = true
	local f = ensureOutput()
	local player = Instance.new("AudioPlayer")
	player.Name = "Preload"
	player.Asset = schedule.asset
	player.Parent = f
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, { player })
	end)
end

-- Cette méthode permet de jouer les murmures d'une Inspect lorsqu'elle démarre (`track` = piste Inspect lancée) : la
-- première occurrence tout de suite, les autres et les extinctions sur les marqueurs ; une interruption les coupe.
function InspectWhispers.start(weaponName: string, track: AnimationTrack)
	local schedule = InspectWhisperRules.SCHEDULES[weaponName]
	if not schedule then
		return
	end
	local startedAt = os.clock()
	local session: { Voice } = {}
	local conns: { RBXScriptConnection } = {}
	for _, occurrence in schedule.occurrences do
		local voice: Voice = { schedule = schedule, occurrence = occurrence }
		table.insert(session, voice)
		table.insert(voices, voice)
		if occurrence.startMarker then
			table.insert(
				conns,
				track:GetMarkerReachedSignal(occurrence.startMarker):Connect(function()
					begin(voice)
				end)
			)
		else
			begin(voice)
		end
		table.insert(
			conns,
			track:GetMarkerReachedSignal(occurrence.fadeMarker):Connect(function()
				if voice.startedAt and not voice.fadeAt then
					voice.fadeAt = os.clock()
				end
			end)
		)
	end

	-- Cette méthode permet de couper les murmures de cette Inspect (fondu court) lorsqu'elle est interrompue.
	local function cut()
		local now = os.clock()
		for _, voice in session do
			voice.cutAt = voice.cutAt or now
		end
	end
	table.insert(
		conns,
		track.Stopped:Connect(function()
			for _, c in conns do
				c:Disconnect()
			end
			if InspectWhisperRules.interrupted(os.clock() - startedAt, track.Length) then
				cut()
			end
		end)
	)
	local character = Players.LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		table.insert(conns, humanoid.Died:Connect(cut))
	end
	if not heartbeat then
		heartbeat = RunService.Heartbeat:Connect(step)
	end
end

return InspectWhispers
