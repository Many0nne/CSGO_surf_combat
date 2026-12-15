-- Sons de retour de touche (#402, #726) : joués pour le seul tireur, en 2D, à chaque touche confirmée par le serveur
-- (HIT_CONFIRM, branché par Hitmarker). Trois sons : touche, tête sans kill, kill (le kill remplace le tick, tête
-- comprise ; l'annonce « Headshot » de KillAnnouncer s'y ajoute). Pas de canal dédié : rattaché au volume général par
-- SoundChannels. Quelques voix par son, jouées à tour de rôle : deux touches rapprochées ne se coupent pas.
-- Sons du Creator Store : touche « hitmarker » (Astraelaa), tête « Head hitmarker » (Astraelaa), kill « heavy
-- hitmarker » (jadenA2007). L'ancien tick « hitmarker_2 » (NeoDoesStuff) n'est plus utilisé.
-- Mesures au volume 1 (AudioAnalyzer, relevé par image ; durée du fichier / montée à 90 % de la crête / crête / RMS) :
--   touche        495 ms / 15 ms  / 0.97 / 0.41 -> volume 0.29 (RMS joué ~0.12)
--   tête          910 ms / 116 ms / 0.79 / 0.24 -> volume 0.49 (RMS joué ~0.12)
--   kill          504 ms / 34 ms  / 1.00 / 0.64 -> volume 0.21 (RMS joué ~0.13)
--   (ancien tick   66 ms / 17 ms  / 1.00 / 0.46, volume 0.2, RMS joué ~0.09)
-- Références : tir AWP joué à 0.5, RMS ~0.10 (sons un peu au-dessus, l'écoute les trouvait trop bas sous le tir) ;
-- voix de KillAnnouncer jouées à 0.5, RMS ~0.20 (le son de kill reste plus bas qu'elles).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local HitSoundRules = require(ReplicatedStorage.Shared.HitSoundRules)

local Kind = HitSoundRules.Kind

local VOICES = 3

local SETTINGS = {
	[Kind.HIT] = { id = "rbxassetid://17724151829", volume = 0.29 },
	[Kind.HEAD] = { id = "rbxassetid://17724154662", volume = 0.49 },
	[Kind.KILL] = { id = "rbxassetid://75881627871349", volume = 0.21 },
}

local HitSound = {}

local voices: { [string]: { Sound } } = {}
local nextVoice: { [string]: number } = {}

-- Cette méthode permet de créer les voix de chaque son une seule fois lorsque le client démarre, pour que les sons
-- soient chargés avant la première touche.
function HitSound.init()
	if next(voices) ~= nil then
		return
	end
	for kind, setting in SETTINGS do
		local list = {}
		for i = 1, VOICES do
			local sound = Instance.new("Sound")
			sound.Name = "HitSound" .. kind .. i
			sound.SoundId = setting.id
			sound.Volume = setting.volume
			sound.Parent = SoundService
			table.insert(list, sound)
		end
		voices[kind] = list
		nextVoice[kind] = 1
	end
end

-- Cette méthode permet de jouer le son de touche, de tête ou de kill lorsqu'une touche est confirmée ; prend la voix
-- suivante du tour pour ne pas couper un son encore en cours.
function HitSound.play(isKill: boolean?, isHeadshot: boolean?)
	HitSound.init()
	local kind = HitSoundRules.kindFor(isKill, isHeadshot)
	local index = nextVoice[kind]
	local sound = voices[kind][index]
	nextVoice[kind] = index % VOICES + 1
	sound.TimePosition = 0
	sound:Play()
end

return HitSound
