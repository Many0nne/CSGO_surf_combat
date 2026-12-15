-- Règles pures des murmures de l'Inspect de MIASMA (#694, validés le 14/12) : un même son joué en plusieurs
-- occurrences, chacune lancée par un marqueur de la piste Inspect (la première à l'appui sur la touche), avec un fondu
-- d'entrée court puis une extinction exponentielle (amplitude × 10^(−dB/20 · x), x de 0 à 1 sur la fenêtre) qui ne
-- s'entend pas couper. Une Inspect interrompue (attaque, changement d'arme, mort) éteint ses murmures en CUT_FADE.
-- Sans Instance : testées sous Lune (tests/specs/InspectWhisperRules.spec.luau), jouées par
-- client/systems/weapon/InspectWhispers.
local InspectWhisperRules = {}

export type Occurrence = {
	startMarker: string?, -- marqueur qui la lance (nil : dès l'appui sur la touche)
	fadeMarker: string, -- marqueur qui commence son extinction
	gainDb: number,
	fade: number, -- durée de l'extinction (s)
}
export type Schedule = {
	asset: string,
	fileOffset: number, -- lecture à partir de cet instant du fichier (s)
	attack: number, -- fondu d'entrée (s)
	fadeDb: number, -- atténuation totale de l'extinction (dB)
	cutFade: number, -- extinction d'une Inspect interrompue (s)
	occurrences: { Occurrence },
}

-- Son retenu : APM « CLUSTER VOCALS 07 » (voix féminines suspendues, 7,15 s). Repères de la piste : 1re occurrence à
-- l'appui, 2e et 3e 0,22 s avant les pivots (2,8 et 3,5 s), extinctions 2,4 → 4,4 s, 3,6 → 5,6 s, sursaut 4,2 → 6,6 s
-- (marqueurs exportés par assets/miasma_viewmodel/export_anims.py).
InspectWhisperRules.SCHEDULES = {
	Miasma = {
		asset = "rbxassetid://9043348152",
		fileOffset = 0.11,
		attack = 0.08,
		fadeDb = 60,
		cutFade = 0.25,
		occurrences = {
			{ startMarker = nil, fadeMarker = "Murmure1Fin", gainDb = -6, fade = 2.0 },
			{ startMarker = "Murmure2", fadeMarker = "Murmure2Fin", gainDb = -3, fade = 2.0 },
			{ startMarker = "Murmure3", fadeMarker = "Sursaut", gainDb = 0, fade = 2.4 },
		},
	} :: Schedule,
} :: { [string]: Schedule }

-- Cette méthode permet de calculer l'amplitude (0..1, avant le volume du canal armes) d'une occurrence lorsqu'on met à
-- jour son volume : gain, fondu d'entrée depuis `sinceStart`, extinction depuis `sinceFade` (nil : pas commencée) sur
-- `fade` secondes ; 0 une fois l'extinction finie.
function InspectWhisperRules.amplitude(
	schedule: Schedule,
	gainDb: number,
	sinceStart: number,
	sinceFade: number?,
	fade: number
): number
	if sinceStart < 0 then
		return 0
	end
	local a = 10 ^ (gainDb / 20)
	if schedule.attack > 0 and sinceStart < schedule.attack then
		a *= sinceStart / schedule.attack
	end
	if sinceFade and sinceFade > 0 then
		if fade <= 0 or sinceFade >= fade then
			return 0
		end
		a *= 10 ^ (-(schedule.fadeDb / 20) * sinceFade / fade)
	end
	return a
end

-- Cette méthode permet de calculer le facteur d'extinction d'une occurrence coupée (Inspect interrompue) `sinceCut`
-- secondes après la coupure : même courbe exponentielle, sur cutFade ; il multiplie l'amplitude, quelle qu'elle soit.
function InspectWhisperRules.cutFactor(schedule: Schedule, sinceCut: number?): number
	if not sinceCut or sinceCut <= 0 then
		return 1
	end
	if sinceCut >= schedule.cutFade then
		return 0
	end
	return 10 ^ (-(schedule.fadeDb / 20) * sinceCut / schedule.cutFade)
end

-- Cette méthode permet de savoir si une occurrence est finie (extinction complète, ou coupure achevée) lorsqu'on
-- décide de la détruire.
function InspectWhisperRules.finished(schedule: Schedule, sinceFade: number?, fade: number, sinceCut: number?): boolean
	return (sinceFade ~= nil and sinceFade >= fade) or (sinceCut ~= nil and sinceCut >= schedule.cutFade)
end

-- Cette méthode permet de savoir si l'arrêt d'une piste Inspect est une interruption (avant sa fin) lorsqu'elle
-- s'arrête : `elapsed` = temps écoulé depuis son lancement, `length` = sa durée ; marge pour la dernière image.
function InspectWhisperRules.interrupted(elapsed: number, length: number): boolean
	return elapsed < length - 0.05
end

return InspectWhisperRules
