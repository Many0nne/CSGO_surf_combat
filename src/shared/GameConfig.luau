-- Alignement en colonnes conservé volontairement
-- stylua: ignore
return {
	ROUND_DURATION     = 300,  -- 5 minutes
	RESPAWN_DELAY      = 2.5,
	RESPAWN_MARGIN     = 3,    -- seconds past RESPAWN_DELAY before a DEAD client asks to spawn again (#245)
	RESULT_DURATION    = 6,    -- seconds of result banner (client) and "result" state (server) before the next round (#300)
	AUTO_SAVE_INTERVAL = 120,  -- seconds between stats auto-saves, only for players with unsaved changes (StatsStore)
	SPAWN_PROTECTION   = 2,    -- seconds of invulnerability after any spawn, dropped at the first shot (#288, SpawnProtection)
	SPAWN_SAFE_RADIUS  = 100,  -- studs : a spawn point closer than this to a living enemy is avoided (#288, SpawnPointRules)
	LEAVE_DEATH_WINDOW = 5,    -- seconds after a hit during which MENU PRINCIPAL counts as a death (#217, LeaveRules)
	MAP_ROTATION       = { "Col", "Huit", "Dizzy", "Radoub" }, -- maps jouées tour à tour, une par round (#594) ; la 1re ouvre le serveur. Col en 1re le temps de son test publié (#646), Huit gardé jusqu'à sa validation
}
