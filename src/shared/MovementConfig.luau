-- Plafonds de vitesse (studs/s), en locales pour en dériver la limite du serveur plus bas (#212).
-- sv_maxvelocity Source (3500 unités/s) × 0,12, le ratio unités Source → studs de RUN_SPEED : horizontal et chute
-- (130 avant #643).
local MAX_HORIZONTAL_SPEED = 420
local MAX_FALL_SPEED = 420
-- Serveur : cas honnête le plus rapide en 3D (plafond horizontal et chute plafonnée, √(420² + 420²) ≈ 594), plus 10
-- de marge, soit 604 (450 avant #643).
local MAX_SPEED_SERVER = math.ceil(math.sqrt(MAX_HORIZONTAL_SPEED ^ 2 + MAX_FALL_SPEED ^ 2)) + 10

-- Alignement en colonnes conservé volontairement
-- stylua: ignore
return {
	-- Vitesses (studs/s)
	RUN_SPEED    = 30,     -- ratio Source: AIR_SPEED_CAP / RUN_SPEED ≈ 30/250 ≈ 0.12
	WALK_SPEED   = 15,     -- 0.5 × RUN_SPEED
	CROUCH_SPEED = 8.4,    -- ≈ 0.28 × RUN_SPEED

	-- Plafond de la vitesse horizontale, au sol, en l'air et en surf (CharacterMotor.move) : 420, cf. plus haut
	MAX_HORIZONTAL_SPEED = MAX_HORIZONTAL_SPEED,

	-- Valeurs Source × 0,12 (#643, choix de l'utilisateur : Source, air strafe intermédiaire) ; sources et mesures :
	-- docs/notes/2026-12-02-preset-source.md ; préréglages Source pur et Ancien (avant #643) : MovementPresets.
	-- Accélération
	GROUND_ACCEL           = 5.5,   -- sv_accelerate CS:GO (× wishspeed) ; doit rester > FRICTION pour atteindre RUN_SPEED
	AIR_ACCEL              = 150,   -- sv_airaccelerate des serveurs de surf
	AIR_SPEED_CAP          = 5.5,   -- GetAirSpeedCap() Source 30 u = 3,6 ; relevé à 4,5 (#643) puis 5,5 (#674, proche d'Ancien : 6)
	FRICTION               = 5.2,   -- sv_friction CS:GO
	STOP_SPEED             = 9.6,   -- sv_stopspeed CS:GO 80 u

	-- Saut / Gravité
	JUMP_VELOCITY     = 36.2392,         -- sv_jump_impulse 301,993377 u = √(2 × 800 × 57)
	GRAVITY           = -96,             -- sv_gravity 800 u
	MAX_FALL_SPEED    = MAX_FALL_SPEED,  -- 420 hors surf, cf. plus haut
	NON_JUMP_VELOCITY = 16.8,            -- NON_JUMP_VELOCITY Source 140 u : montée au-dessus de laquelle aucun sol n'est pris
	JUMP_TICK_GRAVITY = 0.5,             -- gravité du tick de saut de Source (54,65 u de haut à 64 Hz), cf. CharacterMotor

	-- Pentes
	SLOPE_ANGLE_MAX      = 45,
	STEPUP_HEIGHT        = 1.2,
	SLOPE_FRICTION       = 0.1,   -- μ : friction proportionnelle à la force normale sur la pente
	SURF_FRICTION        = 1,     -- surfaceFriction Source sur les rampes surf (réduit l'air accel latéral)
	SLOW_RISE_FRICTION   = 0.25,  -- surfaceFriction Source en l'air, montée lente (0 < Y ≤ NON_JUMP_VELOCITY)
	SURF_NORMAL_Y        = 0.7,   -- seuil unique marchable/surf (≈ cos 45.6°, comme sv_walkable_normal)
	SURF_NORMAL_MIN      = 0.1,   -- borne basse surf : sous ce seuil (face quasi verticale ≥84°) = MUR, pas surf

	-- Échelles (volumes Maps.Map.Ladders, LadderRules) : grimpe façon Source
	LADDER_CLIMB_SPEED = 20,    -- MAX_CLIMB_SPEED Source (200/250 × RUN_SPEED ≈ 24), un peu plus lent
	LADDER_JUMP_OFF    = 30,    -- saut depuis l'échelle : poussée le long de sa normale (Source 270 u/s)
	LADDER_REGRAB      = 0.3,   -- s avant de pouvoir reprendre l'échelle après en avoir sauté

	-- Bunny hop
	BHOP_LAND_WINDOW = 0.1,

	-- Coyote time & jump buffer
	COYOTE_TIME      = 0.09,
	JUMP_BUFFER_TIME = 0.13,

	-- Strafe (tolérance angle supplémentaire vs CS:GO pur)
	-- STRAFE_ASSIST_DEG = 45,

	-- Réseau
	NET_SYNC_RATE    = 20,
	MAX_SPEED_SERVER = MAX_SPEED_SERVER,         -- 604 studs/s soutenus au plus (450 avant #643), remplit le seau de distance du serveur (#172)
	MAX_DELTA_POS    = MAX_SPEED_SERVER * 0.25,  -- 151 : plafond du seau (studs), 0,25 s à MAX_SPEED_SERVER, pour la gigue
	MAX_SILENCE      = 0.5,                      -- s de silence au plus comptées pour un paquet : au-delà, pas plus de budget

	-- Hitbox
	HITBOX_USE_RIG_BOUNDS = true,
	HITBOX_DEBUG          = true,

	-- Debug mouvement : logs verbeux par frame airborne (bhop haute vitesse, jointure rampe/élément)
	MOVE_DEBUG            = false,

	HITBOX_HEAD_BUFFER    = 0.3,
	CHAR_RADIUS        = 1.0,
	CHAR_HEIGHT_STAND  = 4.8,
	CHAR_HEIGHT_CROUCH = 2.4,
}
