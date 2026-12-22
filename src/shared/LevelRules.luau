-- stylua: ignore start
-- Règles pures du niveau de compte (#728, barème validé par l'utilisateur le 21/12/2026, docs/economie.md « Niveau de
-- compte ») : XP d'une manche, courbe des niveaux, caisse et titre des paliers, format de la progression enregistrée
-- (clé `progress` de l'enregistrement de l'inventaire, PlayerInventory_v1, schéma 5 ; fragments de caisse #729 dedans,
-- FragmentRules, schéma 7), attributs lus par le client.
-- Utilisées par le serveur (LevelService, InventoryRules, InventoryStore) et le client (barre du menu, fin de manche,
-- classement Tab, shop), testées (tests/specs/LevelRules.spec.luau).
--
-- Progresser et gagner de la monnaie sont séparés : l'XP n'a aucun plafond (ni par manche, ni par jour) et ne dépend pas
-- des dollars de la manche (plafond `EconomyRules.ROUND_CAP`). Le niveau ne donne aucun avantage de jeu. **L'XP et le
-- niveau ne se vendent jamais** (Robux, gemmes) : sinon la caisse de palier redevient un objet aléatoire payant (doc
-- Roblox « Paid random items », docs/economie.md).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FragmentRules = require(ReplicatedStorage.Shared.FragmentRules)

local LevelRules = {}

export type CrateKind = "basic" | "premium"
-- Bilan d'une manche d'un joueur, mesuré par le serveur (DollarGains) : manche jouée (#401, AFK exclu), kills de joueurs
-- et de bots, humains (manche jouée) finis derrière lui au classement (0 sans autre vrai joueur), XP des primes de mise
-- à prix (#825, somme de `bountyXp` ; absente : aucune)
export type Summary = {
	played: boolean,
	playerKills: number,
	botKills: number,
	beaten: number,
	bountyXp: number?,
}
-- Progression enregistrée : XP totale, plus haut niveau dont la caisse a été donnée, caisses de palier gagnées pas encore
-- ouvertes, clés des dernières manches créditées (une manche rejouée n'est jamais comptée deux fois), fragments de
-- caisse (#729)
export type Progress = {
	xp: number,
	rewarded: number,
	crates: { basic: number, premium: number },
	rounds: { string },
	fragments: FragmentRules.Fragments,
}
-- Résultat d'une manche créditée : XP ajoutée, niveaux avant et après, caisses de palier données (dans l'ordre des
-- niveaux), fragments de caisse ajoutés et caisses qu'ils ont données (#729, nil sans fragments à créditer)
export type Applied = {
	gained: number,
	levelBefore: number,
	levelAfter: number,
	crates: { CrateKind },
	fragments: FragmentRules.Applied?,
}

-- XP d'une manche (barème de l'étape 1 de #728, simulé : tools/economy/simulate_levels.luau)
LevelRules.ROUND_PLAYED      = 100  -- manche jouée (même règle que les dollars, EconomyRules.played)
LevelRules.PLAYER_KILL       = 20   -- 1er kill de joueur de la manche
LevelRules.PLAYER_KILL_DECAY = 0.9  -- chaque kill de joueur suivant vaut 0,9 fois le précédent
LevelRules.BOT_KILL          = 10   -- 1er kill de bot : moitié d'un kill de joueur
LevelRules.BOT_KILL_DECAY    = 0.85 -- chaque kill de bot suivant vaut 0,85 fois le précédent (~67 XP au plus)
LevelRules.PLACE_PER_HUMAN   = 25   -- par humain fini derrière soi ; la victoire est comprise dans la place
LevelRules.PLACE_MAX_HUMANS  = 7    -- serveur de 8 joueurs
-- Prime de mise à prix (#825, choix de l'utilisateur du 22/12/2026), en plus du kill ; non comprise dans la simulation.
-- Moitié moins à chaque prime suivante du même tueur dans la manche, joueurs et bots confondus
LevelRules.BOUNTY_PLAYER     = 100  -- joueur mis à prix abattu
LevelRules.BOUNTY_BOT        = 50   -- bot mis à prix abattu : moitié d'un joueur, comme un kill
LevelRules.BOUNTY_DECAY      = 0.5  -- 100, 50, 25… (bot : 50, 25, 13…)
-- Courbe linéaire : passer du niveau n au niveau n + 1 coûte LEVEL_BASE + LEVEL_STEP × (n − 1) XP
LevelRules.LEVEL_BASE        = 400
LevelRules.LEVEL_STEP        = 40
-- Paliers : une caisse basique tous les CRATE_EVERY niveaux, premium à la place aux multiples de PREMIUM_EVERY
LevelRules.CRATE_EVERY       = 5
LevelRules.PREMIUM_EVERY     = 25
-- Garde-fous du format enregistré
LevelRules.MAX_XP            = 999_999_999_999 -- XP totale au plus (comme WalletRules.MAX_BALANCE)
LevelRules.MAX_CRATES        = 999             -- caisses de palier en attente au plus, par gamme
LevelRules.MAX_ROUND_KEYS    = 20              -- dernières manches retenues
LevelRules.MAX_ROUND_KEY_LENGTH = 64

-- Titres (choisis par l'utilisateur, 21/12/2026) : le plus haut titre atteint s'affiche sous le niveau ; texte
-- français, traduit par Locale (en/Menu)
LevelRules.TITLES = {
	{ level = 1,   title = "RECRUE" },
	{ level = 10,  title = "SURFEUR" },
	{ level = 20,  title = "TIREUR" },
	{ level = 30,  title = "VÉTÉRAN" },
	{ level = 40,  title = "ÉLITE" },
	{ level = 50,  title = "AS" },
	{ level = 75,  title = "MAÎTRE" },
	{ level = 100, title = "LÉGENDE" },
} :: { { level: number, title: string } }

-- Attributs informatifs du Player, posés par le serveur, jamais relus par lui : XP totale (le client en tire niveau et
-- jauge), niveau (classement Tab des autres joueurs), XP de la dernière manche (effacée à chaque apparition), caisses
-- de palier à ouvrir par gamme
LevelRules.XP_ATTRIBUTE      = "AccountXp"
LevelRules.LEVEL_ATTRIBUTE   = "AccountLevel"
LevelRules.ROUND_ATTRIBUTE   = "RoundXp"
LevelRules.CRATE_ATTRIBUTES  = { basic = "TierCratesBasic", premium = "TierCratesPremium" } :: { [CrateKind]: string }
LevelRules.KINDS             = { "basic", "premium" } :: { CrateKind }
-- stylua: ignore end

-- Cette méthode permet de savoir si une valeur est un entier positif ou nul fini sous `max` lorsqu'un champ relu ou un
-- attribut est vérifié.
local function isCount(value: any, max: number): boolean
	return type(value) == "number" and value >= 0 and value <= max and value == math.floor(value)
end

-- Cette méthode permet de savoir si une valeur désigne une gamme de caisse de palier lorsqu'une ouverture est demandée.
function LevelRules.isKind(value: any): boolean
	return value == "basic" or value == "premium"
end

-- Cette méthode permet de calculer la somme de `count` gains décroissants (base × decay^(rang − 1), chacun arrondi à
-- l'unité) lorsque les kills d'une manche sont comptés.
local function decaying(base: number, decay: number, count: number): number
	local sum = 0
	for rank = 1, math.max(math.floor(count), 0) do
		local gain = math.floor(base * decay ^ (rank - 1) + 0.5)
		if gain <= 0 then
			break
		end
		sum += gain
	end
	return sum
end

-- Cette méthode permet de calculer l'XP d'une prime (#825) lorsqu'un tueur abat sa `rank`-ième cible mise à prix de la
-- manche : moitié moins à chaque rang, arrondie à l'unité.
function LevelRules.bountyXp(rank: number, isBot: boolean): number
	local base = if isBot then LevelRules.BOUNTY_BOT else LevelRules.BOUNTY_PLAYER
	return math.floor(base * LevelRules.BOUNTY_DECAY ^ (math.max(rank, 1) - 1) + 0.5)
end

-- Cette méthode permet de calculer l'XP d'une manche lorsqu'elle se termine : 0 si elle n'est pas jouée (AFK, #401),
-- sinon manche jouée, kills décroissants (bot moitié d'un joueur), place parmi les humains et primes. Sans plafond.
function LevelRules.roundXp(summary: Summary): number
	if not summary.played then
		return 0
	end
	return LevelRules.ROUND_PLAYED
		+ decaying(LevelRules.PLAYER_KILL, LevelRules.PLAYER_KILL_DECAY, summary.playerKills)
		+ decaying(LevelRules.BOT_KILL, LevelRules.BOT_KILL_DECAY, summary.botKills)
		+ LevelRules.PLACE_PER_HUMAN * math.clamp(math.floor(summary.beaten), 0, LevelRules.PLACE_MAX_HUMANS)
		+ (summary.bountyXp or 0)
end

-- Cette méthode permet de donner l'XP à gagner pour passer du niveau `level` au suivant lorsqu'une jauge ou la courbe
-- est calculée.
function LevelRules.levelCost(level: number): number
	return LevelRules.LEVEL_BASE + LevelRules.LEVEL_STEP * (math.max(level, 1) - 1)
end

-- Cette méthode permet de donner l'XP totale qu'il faut pour atteindre `level` depuis le niveau 1 lorsque la courbe est
-- inversée : somme des coûts des niveaux 1 à level − 1.
function LevelRules.totalFor(level: number): number
	local k = math.max(level, 1) - 1
	return LevelRules.LEVEL_BASE * k + LevelRules.LEVEL_STEP * k * (k - 1) / 2
end

-- Cette méthode permet de donner le niveau d'une XP totale, l'XP déjà faite dans ce niveau et son coût lorsque le niveau
-- s'affiche ou qu'un passage de palier est cherché ; XP invalide → niveau 1 vide.
function LevelRules.levelOf(xp: any): (number, number, number)
	local total = if isCount(xp, LevelRules.MAX_XP) then xp else 0
	-- totalFor(k + 1) = (STEP/2) k² + (BASE − STEP/2) k : racine positive, puis corrigée des erreurs d'arrondi
	local a, b = LevelRules.LEVEL_STEP / 2, LevelRules.LEVEL_BASE - LevelRules.LEVEL_STEP / 2
	local level = math.floor((-b + math.sqrt(b * b + 4 * a * total)) / (2 * a)) + 1
	while level > 1 and LevelRules.totalFor(level) > total do
		level -= 1
	end
	while LevelRules.totalFor(level + 1) <= total do
		level += 1
	end
	return level, total - LevelRules.totalFor(level), LevelRules.levelCost(level)
end

-- Cette méthode permet de donner la gamme de la caisse gagnée en atteignant `level` lorsqu'un palier est passé ; nil si
-- ce niveau n'est pas un palier.
function LevelRules.crateAt(level: number): CrateKind?
	if level % LevelRules.PREMIUM_EVERY == 0 then
		return "premium"
	elseif level % LevelRules.CRATE_EVERY == 0 then
		return "basic"
	end
	return nil
end

-- Cette méthode permet de donner le titre (texte français) d'un niveau lorsque le menu ou la fin de manche l'affichent :
-- le plus haut titre atteint.
function LevelRules.titleOf(level: number): string
	local title = LevelRules.TITLES[1].title
	for _, entry in LevelRules.TITLES do
		if level >= entry.level then
			title = entry.title
		end
	end
	return title
end

-- Cette méthode permet de créer la progression d'un joueur qui n'en a pas encore (nouveau joueur, enregistrement d'avant
-- le schéma 5).
function LevelRules.empty(): Progress
	return {
		xp = 0,
		rewarded = 1,
		crates = { basic = 0, premium = 0 },
		rounds = {},
		fragments = FragmentRules.empty(),
	}
end

-- Cette méthode permet de savoir si une progression relue est réécrivable lorsqu'un enregistrement est chargé ou
-- fusionné : absente, ou champs du bon type et dans leurs bornes. Toute autre forme coupe la sauvegarde (jamais écrasée).
function LevelRules.isWritable(raw: any): boolean
	if raw == nil then
		return true
	end
	if type(raw) ~= "table" or not isCount(raw.xp, LevelRules.MAX_XP) then
		return false
	end
	if raw.rewarded ~= nil and not isCount(raw.rewarded, math.huge) then
		return false
	end
	if raw.crates ~= nil then
		if type(raw.crates) ~= "table" then
			return false
		end
		for _, kind in LevelRules.KINDS do
			local count = raw.crates[kind]
			if count ~= nil and not isCount(count, LevelRules.MAX_CRATES) then
				return false
			end
		end
	end
	return (raw.rounds == nil or type(raw.rounds) == "table") and FragmentRules.isWritable(raw.fragments)
end

-- Cette méthode permet de relire les clés de manches créditées lorsqu'une progression est relue : chaînes courtes, dans
-- l'ordre, les MAX_ROUND_KEYS plus récentes.
local function readRounds(raw: any): { string }
	local rounds: { string } = {}
	if type(raw) == "table" then
		for _, key in ipairs(raw) do
			if type(key) == "string" and #key > 0 and #key <= LevelRules.MAX_ROUND_KEY_LENGTH then
				table.insert(rounds, key)
			end
		end
	end
	while #rounds > LevelRules.MAX_ROUND_KEYS do
		table.remove(rounds, 1)
	end
	return rounds
end

-- Cette méthode permet de lire une progression (copie assainie) lorsqu'un enregistrement est chargé, fusionné ou vient
-- d'être écrit : absente ou illisible → progression de départ.
function LevelRules.read(raw: any): Progress
	if raw == nil or not LevelRules.isWritable(raw) then
		return LevelRules.empty()
	end
	local crates = if type(raw.crates) == "table" then raw.crates else {}
	return {
		xp = raw.xp,
		rewarded = if raw.rewarded ~= nil then math.max(raw.rewarded, 1) else 1,
		crates = { basic = crates.basic or 0, premium = crates.premium or 0 },
		rounds = readRounds(raw.rounds),
		fragments = FragmentRules.read(raw.fragments),
	}
end

-- Cette méthode permet d'ajouter de l'XP à une progression (manche, mission #731) lorsqu'une transaction la crédite :
-- copie avec une caisse par palier franchi (jamais deux fois pour un même niveau, `rewarded`), et ce qui a changé (nil
-- sans XP à ajouter). Pure ; à l'appelant de garantir qu'un même gain n'est compté qu'une fois.
function LevelRules.addXp(raw: any, gain: number): (Progress, Applied?)
	local progress = LevelRules.read(raw)
	if gain <= 0 then
		return progress, nil
	end
	local levelBefore = LevelRules.levelOf(progress.xp)
	local gained = math.min(gain, LevelRules.MAX_XP - progress.xp)
	progress.xp += gained
	local levelAfter = LevelRules.levelOf(progress.xp)
	local granted: { CrateKind } = {}
	-- Au plafond de caisses en attente, le palier n'est pas marqué récompensé : sa caisse est donnée à la première manche
	-- créditée après une ouverture, au lieu d'être perdue
	local rewardedTo = levelAfter
	for level = progress.rewarded + 1, levelAfter do
		local kind = LevelRules.crateAt(level)
		if kind then
			if progress.crates[kind] >= LevelRules.MAX_CRATES then
				rewardedTo = level - 1
				break
			end
			progress.crates[kind] += 1
			table.insert(granted, kind)
		end
	end
	progress.rewarded = math.max(progress.rewarded, rewardedTo)
	return progress, { gained = gained, levelBefore = levelBefore, levelAfter = levelAfter, crates = granted }
end

-- Cette méthode permet de créditer l'XP d'une manche (`key` : identifiant unique de la manche) à une progression
-- lorsque la transaction de fin de manche s'applique : nil et "duplicate" si cette manche est déjà comptée, "invalid"
-- si la clé ou le gain ne le sont pas ; sinon une copie avec l'XP ajoutée, ses caisses de palier (`addXp`) et les
-- fragments de caisse de la manche (#729, plafond du jour et conversion : FragmentRules.add). Pure.
function LevelRules.applyRound(raw: any, key: any, gain: any, fragments: FragmentRules.Gain?): (Progress?, any)
	if type(key) ~= "string" or #key == 0 or #key > LevelRules.MAX_ROUND_KEY_LENGTH then
		return nil, "invalid"
	end
	if not (isCount(gain, LevelRules.MAX_XP) and gain > 0) then
		return nil, "invalid"
	end
	local progress = LevelRules.read(raw)
	if table.find(progress.rounds, key) then
		return nil, "duplicate"
	end
	local credited, applied = LevelRules.addXp(progress, gain)
	if fragments and applied then
		local room = LevelRules.MAX_CRATES - credited.crates.basic
		credited.fragments, applied.fragments = FragmentRules.add(credited.fragments, fragments, room)
		credited.crates.basic += (applied.fragments :: FragmentRules.Applied).crates
	end
	table.insert(credited.rounds, key)
	while #credited.rounds > LevelRules.MAX_ROUND_KEYS do
		table.remove(credited.rounds, 1)
	end
	return credited, applied
end

-- Cette méthode permet de retirer une caisse de palier de la gamme `kind` lorsque son ouverture s'écrit : nil et "none"
-- s'il n'en reste pas dans la progression stockée. Pure : copie.
function LevelRules.takeCrate(raw: any, kind: CrateKind): (Progress?, string?)
	local progress = LevelRules.read(raw)
	if not LevelRules.isKind(kind) or progress.crates[kind] <= 0 then
		return nil, "none"
	end
	progress.crates[kind] -= 1
	return progress
end

-- Cette méthode permet de relire un attribut entier du Player (XP, niveau, caisses) lorsque le client l'affiche ; nil
-- (pas chargé) si l'attribut est absent ou invalide.
function LevelRules.decode(value: any): number?
	return if isCount(value, LevelRules.MAX_XP) then value else nil
end

-- Cette méthode permet de donner le niveau d'une XP totale et la part de la jauge déjà remplie (0 à 1) lorsque la barre
-- du menu ou la fin de manche dessinent la jauge.
function LevelRules.gauge(xp: any): (number, number)
	local level, into, cost = LevelRules.levelOf(xp)
	return level, math.clamp(into / cost, 0, 1)
end

-- Segment de l'animation de la jauge : niveau affiché pendant le segment, remplissage de départ et d'arrivée (0 à 1)
export type GaugeStep = { level: number, from: number, to: number }

-- Cette méthode permet de découper le remplissage de la jauge de `before` à `after` XP en segments, un par niveau
-- traversé (jauge pleine, puis vide au niveau suivant), lorsque l'écran de fin de manche anime le gain ; au plus
-- `maxSteps` segments (les premiers niveaux d'un très gros gain sont sautés, le dernier est toujours joué).
function LevelRules.gaugeSteps(before: number, after: number, maxSteps: number?): { GaugeStep }
	local startLevel, startFill = LevelRules.gauge(before)
	local endLevel, endFill = LevelRules.gauge(math.max(after, before))
	local steps: { GaugeStep } = {}
	for level = startLevel, endLevel do
		table.insert(steps, {
			level = level,
			from = if level == startLevel then startFill else 0,
			to = if level == endLevel then endFill else 1,
		})
	end
	local limit = math.max(maxSteps or 4, 1)
	while #steps > limit do
		table.remove(steps, 1)
	end
	return steps
end

-- Cette méthode permet de lister les caisses de palier gagnées entre deux XP (gammes, dans l'ordre des niveaux)
-- lorsque l'écran de fin de manche annonce les caisses de la manche.
function LevelRules.cratesBetween(before: number, after: number): { CrateKind }
	local kinds: { CrateKind } = {}
	for level = LevelRules.levelOf(before) + 1, LevelRules.levelOf(after) do
		local kind = LevelRules.crateAt(level)
		if kind then
			table.insert(kinds, kind)
		end
	end
	return kinds
end

-- Cette méthode permet de donner le libellé court d'un niveau (« NIV. 12 ») lorsque le classement Tab ou la barre du
-- menu l'affichent ; texte français à traduire par Locale (gabarit « NIV. {n} »).
LevelRules.SHORT_LABEL = "NIV. {n}"

return LevelRules
