-- Préréglages de mouvement (#643) : « Actuel » (MovementConfig tel qu'écrit, par défaut : Source avec un air strafe
-- relevé, choix de l'utilisateur), « Source », aligné sur ce qui est écrit dans Source SDK 2013
-- (src/game/shared/gamemovement.cpp) et sur les valeurs par défaut des cvars de CS:GO, à l'échelle du jeu : 0,12 stud
-- par unité Source (RUN_SPEED 30 = 250 u/s, vitesse au couteau), et « Ancien », le réglage d'avant #643 (retour
-- arrière).
-- Un préréglage se joue en réécrivant en place les clés de MovementConfig : tout module qui lit `Config.X` au moment
-- du calcul suit la bascule, sans redémarrer. Seul le client bascule (MovementPresetSwitch : Studio, ou créateur du
-- jeu publié) : serveur et bots restent sur Actuel. L'anti-triche prend le plus permissif des préréglages dans Studio
-- (GUARD) et, en jeu publié, pour le seau de distance du seul joueur qui peut basculer (playerLimits).
-- Valeurs sourcées (fichier et ligne) et mesures : docs/notes/2026-12-02-preset-source.md.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local PerfRules = require(ReplicatedStorage.Shared.PerfRules)

local MovementPresets = {}

-- Stud par unité Source : RUN_SPEED (30 studs/s) / 250 u/s.
MovementPresets.SCALE = 0.12
MovementPresets.ACTUEL = "Actuel"
MovementPresets.SOURCE = "Source"
MovementPresets.ANCIEN = "Ancien"
MovementPresets.DEFAULT = MovementPresets.ACTUEL
-- Ordre de la bascule (touche de debug) et noms acceptés par l'attribut joueur.
MovementPresets.NAMES = { MovementPresets.ACTUEL, MovementPresets.SOURCE, MovementPresets.ANCIEN }
-- Attribut joueur qui choisit le préréglage du client (Studio : MCP en contexte Client, ou la touche de debug).
MovementPresets.ATTRIBUTE = "MovementPreset"

local S = MovementPresets.SCALE

-- Alignement en colonnes conservé volontairement
-- stylua: ignore
local SOURCE = {
	GRAVITY              = -800 * S,         -- sv_gravity 800 (movevars_shared.cpp:37, DEFAULT_GRAVITY_STRING) : -96
	MAX_FALL_SPEED       = 3500 * S,         -- sv_maxvelocity 3500 par axe, chute comprise (CheckVelocity) : 420
	AIR_SPEED_CAP        = 30 * S,           -- GetAirSpeedCap() 30 (gamemovement.h:104), sv_air_max_wishspeed 30 : 3,6
	AIR_ACCEL            = 150,              -- sv_airaccelerate des serveurs de surf (Momentum, mode Surf : 150)
	JUMP_VELOCITY        = 301.993377 * S,   -- sv_jump_impulse CS:GO = √(2 × 800 × 57) (Momentum GetJumpFactor) : 36,24
	JUMP_TICK_GRAVITY    = 0.5,              -- tick du saut : StartGravity + FinishGravity (CheckJumpButton), CharacterMotor
	FRICTION             = 5.2,              -- sv_friction CS:GO
	GROUND_ACCEL         = 5.5,              -- sv_accelerate CS:GO
	STOP_SPEED           = 80 * S,           -- sv_stopspeed CS:GO : 9,6
	NON_JUMP_VELOCITY    = 140 * S,          -- NON_JUMP_VELOCITY (CategorizePosition) : au-dessus, pas de sol : 16,8
	SLOW_RISE_FRICTION   = 0.25,             -- m_surfaceFriction, montée lente sans sol marchable (CategorizePosition)
}

-- Ancien : réglage d'avant #643 (air strafe plus fort, gravité plus forte, chute plafonnée à 130, sol plus vif).
-- stylua: ignore
local ANCIEN = {
	GRAVITY              = -110,
	MAX_FALL_SPEED       = 130,
	AIR_SPEED_CAP        = 6,
	AIR_ACCEL            = 150,
	JUMP_VELOCITY        = 38,
	JUMP_TICK_GRAVITY    = 0,
	FRICTION             = 8,
	GROUND_ACCEL         = 12,
	STOP_SPEED           = 2,
	NON_JUMP_VELOCITY    = 19,
	SLOW_RISE_FRICTION   = 1,
}

-- Actuel : les mêmes clés lues dans MovementConfig au chargement, avant toute bascule (apply est dans ce module).
local ACTUEL = {}
for key in SOURCE do
	ACTUEL[key] = (MovementConfig :: any)[key]
end

local PRESETS =
	{ [MovementPresets.ACTUEL] = ACTUEL, [MovementPresets.SOURCE] = SOURCE, [MovementPresets.ANCIEN] = ANCIEN }
local active = MovementPresets.DEFAULT

-- Cette méthode permet de lire les valeurs d'un préréglage (copie) lorsqu'un test ou une mesure les compare ; nil si
-- le nom est inconnu.
function MovementPresets.values(name: string): { [string]: number }?
	local preset = PRESETS[name]
	return if preset then table.clone(preset) else nil
end

-- Cette méthode permet de jouer un préréglage lorsque le client (ou une mesure) bascule : ses clés sont réécrites en
-- place dans MovementConfig. Renvoie false sans rien changer si le nom est inconnu.
function MovementPresets.apply(name: string): boolean
	local preset = PRESETS[name]
	if not preset then
		return false
	end
	for key, value in preset do
		(MovementConfig :: any)[key] = value
	end
	active = name
	return true
end

-- Cette méthode permet de connaître le préréglage joué lorsque l'interface ou une mesure l'affiche.
function MovementPresets.active(): string
	return active
end

-- Cette méthode permet de donner le préréglage suivant lorsque la touche de debug fait défiler la liste.
function MovementPresets.nextName(name: string): string
	local names = MovementPresets.NAMES
	for i, n in names do
		if n == name then
			return names[i % #names + 1]
		end
	end
	return MovementPresets.DEFAULT
end

-- Cette méthode permet de savoir si le moteur tourne dans Studio lorsque les limites globales de l'anti-triche sont
-- calculées. Hors Roblox (tests Lune sans RunService simulé) : non.
local function inStudio(): boolean
	local ok, studio = pcall(function()
		return game:GetService("RunService"):IsStudio()
	end)
	return ok and studio == true
end

-- true dans Studio : tout client peut y jouer un autre préréglage que celui par défaut.
MovementPresets.SWITCHABLE = inStudio()
-- Attribut du Player posé par le serveur (canSwitch) : le client ne bascule que s'il est vrai, et le serveur ne donne
-- qu'à lui les limites élargies du seau de distance (playerLimits).
MovementPresets.SWITCH_ATTRIBUTE = "MovementPresetSwitchable"

-- Cette méthode permet de savoir si un joueur peut changer de préréglage lorsqu'il arrive : tout le monde dans Studio,
-- en jeu publié le seul créateur du jeu (comme l'overlay F3, PerfRules.canUse), pour comparer en ligne.
function MovementPresets.canSwitch(isStudio: boolean, userId: number, creatorId: number, ownedByUser: boolean): boolean
	return PerfRules.canUse(isStudio, userId, creatorId, ownedByUser)
end

-- Cette méthode permet de prendre, parmi les préréglages jouables (tous si wide, celui par défaut sinon), la valeur
-- d'une clé qui rend l'anti-triche le plus permissif (pick = math.max ou math.min).
local function extreme(key: string, pick: (number, number) -> number, wide: boolean): number
	local value = PRESETS[MovementPresets.DEFAULT][key]
	if wide then
		for _, preset in PRESETS do
			value = pick(value, preset[key])
		end
	end
	return value
end

export type Limits = {
	MAX_SPEED_SERVER: number,
	MAX_DELTA_POS: number,
	GRAVITY: number,
	JUMP_VELOCITY: number,
	MAX_FALL_SPEED: number,
}

-- Cette méthode permet de calculer les limites de l'anti-triche lorsqu'elles doivent couvrir tous les préréglages
-- (wide : vitesse 3D √(420² + 420²) + 10 = 604, gravité la plus faible, saut le plus haut, chute plafonnée la plus
-- lente) ou le seul préréglage par défaut (450 comme MovementConfig, enveloppe d'Actuel).
local function limits(wide: boolean): Limits
	local fastestFall = extreme("MAX_FALL_SPEED", math.max, wide)
	-- Jamais sous la limite de MovementConfig (même formule) : sans bascule, c'est elle, à l'identique
	local speed = math.max(
		MovementConfig.MAX_SPEED_SERVER,
		math.ceil(math.sqrt(MovementConfig.MAX_HORIZONTAL_SPEED ^ 2 + fastestFall ^ 2)) + 10
	)
	return {
		MAX_SPEED_SERVER = speed,
		MAX_DELTA_POS = speed * 0.25, -- 0,25 s à MAX_SPEED_SERVER, pour la gigue (comme MovementConfig)
		GRAVITY = extreme("GRAVITY", math.max, wide), -- négative : la plus proche de 0
		JUMP_VELOCITY = extreme("JUMP_VELOCITY", math.max, wide),
		MAX_FALL_SPEED = extreme("MAX_FALL_SPEED", math.min, wide),
	}
end

-- Limites globales de l'anti-triche (enveloppe du vol, rembobinage des tirs, douilles) : tous les préréglages dans
-- Studio, celui par défaut en jeu publié.
MovementPresets.GUARD = limits(MovementPresets.SWITCHABLE)
-- Limites couvrant tous les préréglages, données au seau de distance d'un joueur qui peut basculer (playerLimits).
MovementPresets.WIDE = limits(true)

-- Cette méthode permet de donner au seau de distance d'un joueur ses limites lorsque le serveur commence à le suivre :
-- élargies s'il peut basculer (attribut SWITCH_ATTRIBUTE), globales sinon.
function MovementPresets.playerLimits(canSwitch: boolean): Limits
	return if canSwitch then MovementPresets.WIDE else MovementPresets.GUARD
end

return MovementPresets
