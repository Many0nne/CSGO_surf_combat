-- stylua: ignore start
-- Règles pures des gains en dollars en jouant (#394, barème de #736) : valeur décroissante des kills d'une manche,
-- manche jouée, victoire et place (seuls les humains battus comptent), plafond de la manche, attribut informatif lu par
-- le client (bandeau de fin de manche). Utilisées par le serveur (DollarGains, InventoryStore) et le client (RoundHUD,
-- MainMenu), testées (tests/specs/EconomyRules.spec.luau).
--
-- Un kill est crédité tout de suite, à la valeur de son rang dans la manche (le n-ième kill de joueur vaut
-- PLAYER_KILL × PLAYER_KILL_DECAY^(n-1), idem pour les bots) ; manche jouée, victoire et place en fin de manche. Chaque
-- gain passe par le plafond de la manche (ce qui reste sous ROUND_CAP). Pas de plafond par jour depuis #736 : la
-- décroissance dans la manche suffit à ce que farmer ne paie pas (simulation : docs/economie.md, « Deux monnaies »).
local EconomyRules = {}

-- Interrupteur du shop (#744), coupé en attendant la caisse de saison (#730) : ni onglet SHOP, ni tenues, ni récompense
-- du jour, ni packs de gemmes (client) ; `BuyCrate`, `BuyOutfit`, `ClaimDailyReward`, `BuyCreditPack` refusés
-- `disabled` (serveur). Un reçu Robux déjà payé reste accordé (ProcessReceipt inchangé). Les gains en dollars ont leur
-- propre interrupteur (EARNING_ENABLED). Cf. docs/economie.md.
EconomyRules.SHOP_ENABLED   = false
-- Interrupteur des gains en dollars en jouant (#736) : kills et fin de manche crédités, solde en dollars au menu et
-- « +N $ » sur le bandeau de fin de manche. Indépendant du shop.
EconomyRules.EARNING_ENABLED = true
-- Motif de refus des remotes d'achat et de récompense tant que SHOP_ENABLED est coupé
EconomyRules.DISABLED_REASON = "disabled"
-- Rouvrir le shop dans Studio seulement (#772, étape 7), sans toucher à SHOP_ENABLED : attribut posé sur le Workspace en
-- mode Edit, avant Play (lu au chargement des modules). Ignoré hors Studio. Cf. docs/economie.md.
EconomyRules.DEBUG_SHOP_ATTRIBUTE = "DebugShopEnabled"

-- Cette méthode permet de savoir si le shop est ouvert lorsqu'un écran ou un remote en dépend : SHOP_ENABLED, ou dans
-- Studio seulement l'attribut de debug du Workspace (DEBUG_SHOP_ATTRIBUTE à true). Hors Studio : SHOP_ENABLED seul.
function EconomyRules.shopEnabled(): boolean
	if EconomyRules.SHOP_ENABLED then
		return true
	end
	-- Services lus à l'appel (pas au chargement) : les tests Lune qui ne les simulent pas restent sur SHOP_ENABLED
	local ok, enabled = pcall(function()
		if not game:GetService("RunService"):IsStudio() then
			return false
		end
		return game:GetService("Workspace"):GetAttribute(EconomyRules.DEBUG_SHOP_ATTRIBUTE) == true
	end)
	return ok and enabled == true
end

-- Barème en dollars (#736, variante A de la simulation, échelle « à la CS »)
EconomyRules.ROUND_PLAYED      = 5_000  -- manche jouée (au moins un kill, ou PLAYED_ALIVE_SECONDS en vie avec une activité réelle)
EconomyRules.PLAYER_KILL       = 2_500  -- 1er kill de joueur de la manche
EconomyRules.PLAYER_KILL_DECAY = 0.9    -- chaque kill de joueur suivant vaut 0,9 fois le précédent
EconomyRules.BOT_KILL          = 500    -- 1er kill de bot de la manche
EconomyRules.BOT_KILL_DECAY    = 0.85   -- chaque kill de bot suivant vaut 0,85 fois le précédent (~3 300 $ au plus par manche)
EconomyRules.ROUND_WON         = 10_000 -- victoire avec au moins WIN_FULL_HUMANS autres humains en jeu
EconomyRules.WIN_FULL_HUMANS   = 3      -- humains adverses pour une victoire pleine (moins : au prorata)
EconomyRules.WIN_VS_BOTS_SHARE = 0.5    -- part de ROUND_WON d'une victoire sans autre humain (seul contre des bots)
EconomyRules.PLACE_PER_HUMAN   = 1_500  -- par humain fini derrière soi au classement de la manche
EconomyRules.PLACE_MAX_HUMANS  = 3      -- humains battus comptés au plus
EconomyRules.ROUND_CAP         = 40_000 -- plafond par manche (kills, manche jouée, victoire et place réunis)
EconomyRules.ROUNDING          = 10     -- un gain est arrondi à la dizaine de dollars
-- Temps en vie dans la manche (cumulé sur ses vies) qui fait compter une manche sans kill : écarte l'AFK qui ne fait
-- qu'apparaître
EconomyRules.PLAYED_ALIVE_SECONDS = 120
-- Activité réelle exigée en plus du temps en vie pour une manche sans kill (#401), mesurée par le serveur : portée
-- (studs), plus grand écart horizontal au point d'apparition en cumulant les pas acceptés sans signalement par
-- CharacterSync (un aller-retour sur place ne l'augmente pas), ou touches qui ont fait des dégâts (tir ou coup de mêlée
-- validés). Un joueur immobile reste à 0 stud, un surf de 137 s sans kill fait 538 studs (16/11/2026, docs/economie.md).
EconomyRules.PLAYED_MIN_REACH = 150
EconomyRules.PLAYED_MIN_HITS  = 1
EconomyRules.SECONDS_PER_DAY  = 86400

-- Attribut informatif du Player, posé par le serveur, jamais relu par lui : dollars gagnés dans la dernière manche
-- jouée (nombre, effacé à chaque apparition)
EconomyRules.ROUND_ATTRIBUTE = "RoundDollars"
-- stylua: ignore end

-- Cette méthode permet de savoir si une valeur est un entier positif ou nul fini (montant, jour, compteur) lorsqu'une
-- entrée ou un attribut est vérifié.
local function isCount(value: any): boolean
	return type(value) == "number" and value >= 0 and value < math.huge and value == math.floor(value)
end

-- Cette méthode permet d'arrondir un gain à EconomyRules.ROUNDING dollars lorsqu'il est calculé.
local function round(amount: number): number
	local step = EconomyRules.ROUNDING
	return math.floor(amount / step + 0.5) * step
end

-- Cette méthode permet de calculer le jour UTC (jours depuis l'epoch Unix) d'un instant `os.time()` lorsque la
-- récompense du jour est datée.
function EconomyRules.day(unixTime: number): number
	return unixTime // EconomyRules.SECONDS_PER_DAY
end

-- Cette méthode permet de donner les secondes jusqu'au prochain minuit UTC lorsque la récompense du jour affiche son
-- compte à rebours ; toujours entre 0 (exclu) et SECONDS_PER_DAY.
function EconomyRules.secondsUntilNextDay(unixTime: number): number
	return EconomyRules.SECONDS_PER_DAY - unixTime % EconomyRules.SECONDS_PER_DAY
end

-- Cette méthode permet de savoir si un jour relu (portefeuille, attribut) est valide.
function EconomyRules.isDay(value: any): boolean
	return isCount(value)
end

-- Cette méthode permet de donner la valeur d'un kill lorsqu'un joueur tue : `rank` est le rang de ce kill parmi ses
-- kills du même type (joueur ou bot) dans la manche, 1 pour le premier ; chaque rang vaut un peu moins que le précédent.
function EconomyRules.killGain(victimIsBot: boolean, rank: number): number
	local base = if victimIsBot then EconomyRules.BOT_KILL else EconomyRules.PLAYER_KILL
	local decay = if victimIsBot then EconomyRules.BOT_KILL_DECAY else EconomyRules.PLAYER_KILL_DECAY
	return round(base * decay ^ (math.max(rank, 1) - 1))
end

-- Activité d'un joueur dans une manche, mesurée par le serveur (#401) : portée (studs, plus grand écart horizontal au
-- point d'apparition de chaque vie, additionné sur ses vies) et touches qui ont fait des dégâts
export type Activity = { reach: number, hits: number }
-- Classement d'un joueur parmi les humains en fin de manche : autres humains en jeu, et ceux finis derrière lui
export type Standing = { humans: number, beaten: number }

-- Cette méthode permet de savoir si une activité mesurée par le serveur est réelle lorsqu'une manche sans kill se
-- termine : portée d'au moins PLAYED_MIN_REACH studs, ou PLAYED_MIN_HITS touches.
function EconomyRules.isActive(activity: Activity): boolean
	return activity.reach >= EconomyRules.PLAYED_MIN_REACH or activity.hits >= EconomyRules.PLAYED_MIN_HITS
end

-- Cette méthode permet de savoir si une manche compte comme jouée lorsqu'elle se termine : au moins un kill, ou
-- PLAYED_ALIVE_SECONDS cumulées en vie avec une activité réelle (#401 : un AFK que personne ne tue ne compte pas).
function EconomyRules.played(kills: number, aliveSeconds: number, activity: Activity): boolean
	return kills > 0 or (aliveSeconds >= EconomyRules.PLAYED_ALIVE_SECONDS and EconomyRules.isActive(activity))
end

-- Cette méthode permet de calculer la longueur (studs) d'un écart horizontal (dx, dz) lorsque la portée d'un joueur
-- est mesurée : la hauteur (chute, saut sur place) n'y entre pas.
function EconomyRules.horizontalLength(dx: number, dz: number): number
	return math.sqrt(dx * dx + dz * dz)
end

-- Cette méthode permet de calculer la prime de victoire lorsqu'un joueur gagne la manche : pleine avec WIN_FULL_HUMANS
-- humains adverses, au prorata en dessous mais jamais sous WIN_VS_BOTS_SHARE (la part de seul contre des bots).
function EconomyRules.winGain(humans: number): number
	local share = if humans <= 0
		then EconomyRules.WIN_VS_BOTS_SHARE
		else math.max(
			EconomyRules.WIN_VS_BOTS_SHARE,
			math.min(humans, EconomyRules.WIN_FULL_HUMANS) / EconomyRules.WIN_FULL_HUMANS
		)
	return round(EconomyRules.ROUND_WON * share)
end

-- Cette méthode permet de calculer la prime de place lorsqu'une manche se termine : PLACE_PER_HUMAN par humain fini
-- derrière soi, PLACE_MAX_HUMANS au plus ; les bots battus ne comptent pas.
function EconomyRules.placeGain(beaten: number): number
	return EconomyRules.PLACE_PER_HUMAN * math.clamp(beaten, 0, EconomyRules.PLACE_MAX_HUMANS)
end

-- Cette méthode permet de calculer le gain de fin de manche (manche jouée, victoire, place) avant plafond ; 0 si la
-- manche n'est pas jouée (un vainqueur a forcément un kill, donc une manche jouée).
function EconomyRules.roundGain(
	kills: number,
	aliveSeconds: number,
	activity: Activity,
	won: boolean,
	standing: Standing
): number
	if not EconomyRules.played(kills, aliveSeconds, activity) then
		return 0
	end
	return EconomyRules.ROUND_PLAYED
		+ (if won then EconomyRules.winGain(standing.humans) else 0)
		+ EconomyRules.placeGain(standing.beaten)
end

-- Cette méthode permet d'écrêter un gain à ce qui reste sous le plafond de la manche lorsqu'il est crédité.
function EconomyRules.capRound(amount: number, roundEarned: number): number
	return math.clamp(amount, 0, math.max(EconomyRules.ROUND_CAP - roundEarned, 0))
end

-- Cette méthode permet de savoir si un gain en jouant est permis lorsqu'un kill ou une fin de manche arrive : jamais
-- gains coupés (EARNING_ENABLED), sur un serveur d'entraînement (#345) ni hors d'une manche active.
function EconomyRules.canEarn(training: boolean, roundActive: boolean): boolean
	return EconomyRules.EARNING_ENABLED and not training and roundActive
end

-- Cette méthode permet de décider le montant que montre le bandeau de fin de manche (« +N $ ») lorsqu'il s'affiche ; nil
-- s'il n'y a rien à dire (gains coupés, attribut absent, manche sans gain).
function EconomyRules.roundBanner(roundDollars: any): number?
	if not EconomyRules.EARNING_ENABLED or not isCount(roundDollars) or roundDollars <= 0 then
		return nil
	end
	return roundDollars
end

return EconomyRules
