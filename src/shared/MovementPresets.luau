-- Préréglages de mouvement (#643) : « Actuel » (MovementConfig tel qu'écrit, par défaut) et « Source », aligné sur
-- ce qui est écrit dans Source SDK 2013 (src/game/shared/gamemovement.cpp) et sur les valeurs par défaut des cvars
-- de CS:GO, à l'échelle du jeu : 0,12 stud par unité Source (RUN_SPEED 30 = 250 u/s, vitesse au couteau).
-- Un préréglage se joue en réécrivant en place les clés de MovementConfig : tout module qui lit `Config.X` au moment
-- du calcul suit la bascule, sans redémarrer. Seul le client bascule (MovementPresetSwitch, Studio) : serveur et bots
-- restent sur Actuel ; dans Studio, les limites de l'anti-triche prennent le plus permissif des préréglages (GUARD),
-- en jeu publié celles du seul préréglage par défaut.
-- Valeurs sourcées (fichier et ligne) et mesures : docs/notes/2026-12-02-preset-source.md.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)

local MovementPresets = {}

-- Stud par unité Source : RUN_SPEED (30 studs/s) / 250 u/s.
MovementPresets.SCALE = 0.12
MovementPresets.ACTUEL = "Actuel"
MovementPresets.SOURCE = "Source"
MovementPresets.DEFAULT = MovementPresets.ACTUEL
-- Ordre de la bascule (touche de debug) et noms acceptés par l'attribut joueur.
MovementPresets.NAMES = { MovementPresets.ACTUEL, MovementPresets.SOURCE }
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

-- Actuel : les mêmes clés lues dans MovementConfig au chargement, avant toute bascule (apply est dans ce module).
local ACTUEL = {}
for key in SOURCE do
	ACTUEL[key] = (MovementConfig :: any)[key]
end

local PRESETS = { [MovementPresets.ACTUEL] = ACTUEL, [MovementPresets.SOURCE] = SOURCE }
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

-- Cette méthode permet de savoir si un client peut changer de préréglage lorsque les limites de l'anti-triche sont
-- calculées : Studio seulement (MovementPresetSwitch). Hors Roblox (tests Lune sans RunService simulé) : non.
local function switchable(): boolean
	local ok, studio = pcall(function()
		return game:GetService("RunService"):IsStudio()
	end)
	return ok and studio == true
end

-- true dans Studio : un client peut y jouer un autre préréglage que celui par défaut.
MovementPresets.SWITCHABLE = switchable()
-- Attribut de ReplicatedStorage posé par le serveur (SWITCHABLE du serveur) : le client ne bascule que s'il est vrai,
-- sinon ses mouvements Source seraient corrigés (Team Test : client dans Studio, serveur peut-être pas).
MovementPresets.SWITCH_ATTRIBUTE = "MovementPresetSwitchable"

-- Cette méthode permet de prendre, parmi les préréglages qu'un client peut jouer (tous dans Studio, celui par défaut
-- ailleurs), la valeur d'une clé qui rend l'anti-triche le plus permissif (pick = math.max ou math.min).
local function extreme(key: string, pick: (number, number) -> number): number
	local value = PRESETS[MovementPresets.DEFAULT][key]
	if MovementPresets.SWITCHABLE then
		for _, preset in PRESETS do
			value = pick(value, preset[key])
		end
	end
	return value
end

-- Plus haute chute plafonnée (Source : 420) : la vitesse 3D la plus rapide d'un honnête en dépend.
local fastestFall = extreme("MAX_FALL_SPEED", math.max)
-- Jamais sous la limite de MovementConfig (même formule) : en jeu publié, c'est elle, à l'identique
local guardSpeed = math.max(
	MovementConfig.MAX_SPEED_SERVER,
	math.ceil(math.sqrt(MovementConfig.MAX_HORIZONTAL_SPEED ^ 2 + fastestFall ^ 2)) + 10
)

-- Limites de l'anti-triche valables pour tous les préréglages qu'un client peut jouer (dans Studio, Source sans que le
-- serveur le sache) : vitesse 3D (seau de distance, rembobinage des tirs) avec la chute la plus rapide, en Studio
-- √(420² + 420²) + 10 = 604, en jeu publié 450 comme MovementConfig ; enveloppe de vol avec la gravité la plus faible,
-- le saut le plus haut et la chute plafonnée la plus lente (une trajectoire de chaque préréglage reste dessous).
MovementPresets.GUARD = {
	MAX_SPEED_SERVER = guardSpeed,
	MAX_DELTA_POS = guardSpeed * 0.25, -- 0,25 s à MAX_SPEED_SERVER, pour la gigue (comme MovementConfig)
	GRAVITY = extreme("GRAVITY", math.max), -- négative : la plus proche de 0
	JUMP_VELOCITY = extreme("JUMP_VELOCITY", math.max),
	MAX_FALL_SPEED = extreme("MAX_FALL_SPEED", math.min),
}

return MovementPresets
