-- Règles pures du HUD (sans Instance ; modules requis : KeyBindings, InventoryRules, ParticipantRules, ScoreRules) :
-- paliers de vitesse, timer, classement, écran de fin de manche, barre d'armes, affichage des touches, fiche de
-- statistiques de l'accueil.
-- Testées sous Lune (tests/specs/HUDRules.spec.luau).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InventoryRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InventoryRules"))
local KeyBindings = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("KeyBindings"))
local ParticipantRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ParticipantRules"))
local ScoreRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ScoreRules"))

local HUDRules = {}

-- Seuils des paliers de vitesse en studs/s horizontaux (course ≈ 30) ; le dernier passe le compteur au rouge
HUDRules.SPEED_TIERS = {
	{ min = 0, name = "—" },
	{ min = 30, name = "RUN" },
	{ min = 70, name = "FAST" },
	{ min = 120, name = "SURF" },
	{ min = 180, name = "MACH" },
}

-- Vitesse à laquelle la ligne du speedometer est pleine (entrée du dernier palier)
HUDRules.SPEED_FILL_MAX = 180

-- Fin de manche : chrono et filet en rouge, bande « DERNIÈRES 20 SECONDES » (charte Podium, maquette R-Couteau-Fin ;
-- 30 s jusqu'à #792)
HUDRules.LOW_TIME_THRESHOLD = 20

-- Secondes sans changement d'arme avant que la barre ne garde que l'arme en main
HUDRules.WEAPON_BAR_FADE_DELAY = 2.5

-- Compteur de vitesse Podium : segments inclinés sous le chiffre, allumés à mesure que la ligne se remplit
HUDRules.SPEED_SEGMENTS = 6

export type Score = ScoreRules.Score

-- Cette méthode permet de trouver l'index du palier atteint lorsque le speedometer reçoit une vitesse.
function HUDRules.speedTier(speed: number): number
	local index = 1
	for i, tier in HUDRules.SPEED_TIERS do
		if speed >= tier.min then
			index = i
		end
	end
	return index
end

-- Cette méthode permet de calculer la part remplie (0 à 1) de la ligne du speedometer lorsque la vitesse change.
function HUDRules.speedFill(speed: number): number
	return math.clamp(speed / HUDRules.SPEED_FILL_MAX, 0, 1)
end

-- Cette méthode permet de compter les segments allumés du compteur de vitesse lorsque la vitesse change : la ligne
-- (speedFill) découpée en `count` segments, un segment entamé est allumé, aucun à l'arrêt.
function HUDRules.speedSegments(speed: number, count: number?): number
	local total = count or HUDRules.SPEED_SEGMENTS
	return math.clamp(math.ceil(HUDRules.speedFill(speed) * total - 1e-6), 0, total)
end

-- Cette méthode permet d'écrire la ligne d'infos du classement (« FREE FOR ALL · RADOUB · 8 JOUEURS », maquette
-- N-Classement) lorsqu'il se reconstruit : gabarit français et paramètres (Locale) ; sans map, le mode et le nombre.
function HUDRules.leaderboardInfo(mapName: any, count: number): (string, { [string]: any })
	if type(mapName) ~= "string" or mapName == "" then
		return if count == 1 then "FREE FOR ALL · 1 JOUEUR" else "FREE FOR ALL · {n} JOUEURS", { n = count }
	end
	local args = { map = string.upper(mapName), n = count }
	return if count == 1 then "FREE FOR ALL · {map} · 1 JOUEUR" else "FREE FOR ALL · {map} · {n} JOUEURS", args
end

-- Cette méthode permet d'écrire les infos du mode sous le nom de la map à l'arrivée (« FREE FOR ALL · 5 MINUTES », maquette
-- P-Arrivee) lorsque le titre s'affiche : durée de la manche en minutes. Le nombre de joueurs de la maquette n'est pas
-- écrit : à l'arrivée, les scores ne comptent pas encore les bots (« 1 JOUEUR » mesuré en Studio pour 8).
function HUDRules.mapTitleInfo(roundSeconds: number): (string, { [string]: any })
	return "FREE FOR ALL · {m} MINUTES", { m = math.max(1, math.floor(roundSeconds / 60 + 0.5)) }
end

-- Cette méthode permet d'écrire la cause de la mort sous « ÉLIMINÉ » (maquette O-Elimine) lorsque l'annonce de mort
-- arrive : « CHUTE » sans tueur, « PAR {name} · {weapon} » (nom en capitales, arme de HUDRules.killDetail) sinon ;
-- renvoie aussi s'il faut l'icône du tir à la tête (#365).
function HUDRules.deathCause(killer: string?, weapon: string?, headshot: boolean): (string, { [string]: any }?, boolean)
	local detail, showHeadshot = HUDRules.killDetail(killer, weapon, headshot)
	if not killer then
		return detail, nil, false
	end
	if detail == "" then
		return "PAR {name}", { name = string.upper(killer) }, showHeadshot
	end
	return "PAR {name} · {weapon}", { name = string.upper(killer), weapon = detail }, showHeadshot
end

-- Cette méthode permet de savoir si la barre d'armes s'affiche lorsque son service ou l'état du HUD change : en
-- service, HUD ni masqué par le joueur ni effacé par la lunette (HUDRules.hudMasked).
function HUDRules.weaponBarShown(inService: boolean, hud: HUDSnapshot): boolean
	return inService and not HUDRules.hudMasked(hud)
end

-- Cette méthode permet de formater un nombre de secondes en « m:ss » lorsque le timer de round est mis à jour.
function HUDRules.formatTimer(seconds: number): string
	local total = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", total // 60, total % 60)
end

-- Cette méthode permet de savoir si le timer doit passer en alerte lorsque la fin du round approche.
function HUDRules.isLowTime(seconds: number): boolean
	return seconds <= HUDRules.LOW_TIME_THRESHOLD
end

-- Cette méthode permet de trier les scores du meilleur au moins bon lorsque le classement est reconstruit :
-- ordre de ScoreRules.compare (celui du vainqueur), puis ordre alphabétique pour un affichage stable.
function HUDRules.sortScores(scores: { [any]: Score }): { Score }
	local sorted = {}
	for _, score in pairs(scores) do
		table.insert(sorted, score)
	end
	table.sort(sorted, function(a, b)
		local diff = ScoreRules.compare(a, b)
		if diff ~= 0 then
			return diff < 0
		end
		return a.name < b.name
	end)
	return sorted
end

-- Cette méthode permet de retrouver le rang d'un joueur dans un classement trié lorsque le HUD affiche « rang/total ».
function HUDRules.rankOf(sorted: { Score }, name: string): number?
	for i, score in sorted do
		-- Un bot peut porter le même nom qu'un joueur : le rang affiché est celui du joueur
		if score.name == name and not score.isBot then
			return i
		end
	end
	return nil
end

-- Cette méthode permet de formater le ratio kills/morts lorsque la colonne K/D est remplie (morts nulles = kills).
function HUDRules.formatKD(kills: number, deaths: number): string
	if deaths == 0 then
		return string.format("%.2f", kills)
	end
	return string.format("%.2f", kills / deaths)
end

-- Valeur affichée sur la fiche de l'accueil (#301) tant que les statistiques ne sont pas connues (chargement en cours ou
-- en échec) : pas de faux zéros
HUDRules.STATS_UNKNOWN = "—"

-- Compteurs relus de l'attribut `PlayerStats` (même forme que StatsRules.Stats), et textes de la fiche prêts à afficher
export type PlayerStats = { kills: number, deaths: number, roundsPlayed: number, roundsWon: number }
export type StatsView = { kills: string, deaths: string, ratio: string, roundsPlayed: string, roundsWon: string }

-- Cette méthode permet d'écrire un compteur lisible lorsque la fiche de l'accueil l'affiche : chiffres complets sous
-- 10 000 (espace des milliers), puis abrégé en k et M, tronqué pour ne jamais grossir le chiffre.
function HUDRules.formatCount(n: number): string
	n = math.max(0, math.floor(n))
	if n < 1000 then
		return tostring(n)
	elseif n < 10000 then
		return string.format("%d %03d", n // 1000, n % 1000)
	end
	local value, suffix = n / 1000, "k"
	if n >= 1000000 then
		value, suffix = n / 1000000, "M"
	end
	if value < 100 then
		return string.format("%.1f%s", math.floor(value * 10) / 10, suffix)
	end
	return string.format("%d%s", math.floor(value), suffix)
end

-- Cette méthode permet de donner le ratio kills/morts de la fiche de l'accueil lorsqu'elle se remplit : celui du
-- classement (formatKD) tant qu'il s'écrit sous 100, au-delà un compteur arrondi comme lui, sans décimale (formatCount).
function HUDRules.statsRatio(kills: number, deaths: number): string
	local ratio = if deaths == 0 then kills else kills / deaths
	-- 99.995 s'écrirait « 100.00 » à deux décimales : il passe déjà sans décimale
	if ratio >= 99.995 then
		return HUDRules.formatCount(math.floor(ratio + 0.5))
	end
	return HUDRules.formatKD(kills, deaths)
end

-- Cette méthode permet de préparer les textes de la fiche de l'accueil lorsque l'attribut `PlayerStats` change
-- (StatsRules.decode) : statistiques non chargées (nil) → STATS_UNKNOWN partout, ratio compris.
function HUDRules.statsView(stats: PlayerStats?): StatsView
	if not stats then
		local u = HUDRules.STATS_UNKNOWN
		return { kills = u, deaths = u, ratio = u, roundsPlayed = u, roundsWon = u }
	end
	return {
		kills = HUDRules.formatCount(stats.kills),
		deaths = HUDRules.formatCount(stats.deaths),
		ratio = HUDRules.statsRatio(stats.kills, stats.deaths),
		roundsPlayed = HUDRules.formatCount(stats.roundsPlayed),
		roundsWon = HUDRules.formatCount(stats.roundsWon),
	}
end

-- Cette méthode permet de calculer les secondes entières restantes avant réapparition lorsque l'overlay de mort tourne.
function HUDRules.secondsLeft(endTime: number, now: number): number
	return math.max(0, math.ceil(endTime - now))
end

-- Cette méthode permet de trouver l'emplacement d'arme voisin (en bouclant) lorsque la molette ou L1/R1 change d'arme ;
-- sans arme en main, on part du premier emplacement vers l'avant et du dernier vers l'arrière.
function HUDRules.cycleSlot(current: number?, count: number, step: number): number?
	if count <= 0 then
		return nil
	end
	if not current then
		return step > 0 and 1 or count
	end
	return (current - 1 + step) % count + 1
end

-- Cette méthode permet de transformer le nom d'un outil en libellé de la barre d'armes lorsqu'un emplacement est créé :
-- espace avant une majuscule qui suit une minuscule ou un chiffre (« M9Bayonet » → « M9 BAYONET »), puis majuscules.
function HUDRules.weaponLabel(toolName: string): string
	local spaced = string.gsub(toolName, "([%l%d])(%u)", "%1 %2")
	return string.upper(spaced)
end

-- Cette méthode permet de trier les noms d'outils dans l'ordre des emplacements (#280 : SNIPER puis COUTEAU, outils
-- hors catalogue à la fin ; à emplacement égal, ordre alphabétique) lorsque la barre d'armes est reconstruite.
function HUDRules.slotOrder(names: { string }): { string }
	local sorted = table.clone(names)
	-- Cette méthode permet de donner le rang d'emplacement d'un outil lorsqu'il est trié (hors catalogue : en dernier).
	local function rank(name: string): number
		local slot = InventoryRules.slotOfTool(name)
		return slot and InventoryRules.slotIndex(slot) or math.huge
	end
	table.sort(sorted, function(a, b)
		local ra, rb = rank(a), rank(b)
		if ra ~= rb then
			return ra < rb
		end
		return a < b
	end)
	return sorted
end

-- Cette méthode permet de savoir si le HUD de jeu (vitesse, barre d'armes, lunette) est affiché lorsque l'état client change :
-- seulement en partie avec un personnage vivant (IN_ROUND), pas au menu, à la mort ni au résultat.
function HUDRules.gameHudVisible(state: string): boolean
	return state == "IN_ROUND"
end

-- État du HUD (#223), tenu par HUDState : état client (GameStateController), menu en partie ouvert (InGameMenu, Réglages
-- compris), lunette affichée (ScopeOverlay), HUD de jeu d'un rejeu (#586, joueur rejoué en vie). La mort est l'état
-- client DEAD. HUD masqué par le joueur (touche `hudKey`, HudToggle) : `hidden`, appliqué selon hudHidden.
export type HUDSnapshot = {
	gameState: string,
	menuOpen: boolean,
	-- Vue du menu en partie (« closed », « main » : accueil, « settings » : Réglages), nil s'il ne s'est jamais ouvert
	menuView: string?,
	scoped: boolean,
	replay: boolean?,
	hidden: boolean?,
}

-- Cette méthode permet de savoir si la touche du HUD peut basculer le masquage lorsqu'elle est pressée : en partie,
-- vivant ou mort (IN_ROUND, DEAD), menu en partie fermé.
function HUDRules.hudToggleAllowed(hud: HUDSnapshot): boolean
	return (hud.gameState == "IN_ROUND" or hud.gameState == "DEAD") and not hud.menuOpen
end

-- Cette méthode permet de savoir si le HUD masqué par le joueur s'applique lorsque l'état du HUD change : seulement en
-- partie (IN_ROUND, DEAD) ; éléments masqués ou non : docs/ui.md « Touche du HUD ».
function HUDRules.hudHidden(hud: HUDSnapshot): boolean
	return hud.hidden == true and (hud.gameState == "IN_ROUND" or hud.gameState == "DEAD")
end

-- Cette méthode permet de savoir si les éléments du HUD de partie s'effacent lorsque l'état du HUD change : HUD masqué
-- par le joueur (hudHidden), ou lunette affichée (décision de l'utilisateur, #792 : en lunette on ne voit que la
-- lunette ; chrono, vitesse, armes, touches, kill feed, série, classement, chat et hitmarker reviennent à sa sortie).
function HUDRules.hudMasked(hud: HUDSnapshot): boolean
	return HUDRules.hudHidden(hud) or hud.scoped
end

-- Cette méthode permet de savoir si une annonce de mise à prix (#825) s'affiche lorsque l'état du HUD change : en partie,
-- vivant ou mort, menu en partie fermé, HUD ni masqué par le joueur ni effacé par la lunette.
function HUDRules.bountyBannerVisible(hud: HUDSnapshot): boolean
	return HUDRules.killFeedVisible(hud.gameState) and not hud.menuOpen and not HUDRules.hudMasked(hud)
end

-- Cette méthode permet de savoir si le hitmarker s'affiche lorsque l'état du HUD change : jamais masqué par la touche du
-- HUD (#223), mais effacé en lunette comme le reste du HUD.
function HUDRules.hitmarkerVisible(hud: HUDSnapshot): boolean
	return not hud.scoped
end

-- Cette méthode permet de savoir si le crosshair de la visée simplifiée (#195) est affiché lorsque le réglage ou l'état du
-- HUD changent : réglage actif, HUD de jeu visible (donc ni menu principal, ni mort, ni résultat), ni lunette ni menu ouvert.
function HUDRules.crosshairVisible(hud: HUDSnapshot, enabled: boolean): boolean
	return enabled
		and (HUDRules.gameHudVisible(hud.gameState) or hud.replay == true)
		and not hud.scoped
		and not hud.menuOpen
end

-- Affichage des touches (#197) : une entrée par action, placée sur une grille (colonne, rangée, largeur en cases).
-- `keys` : noms d'Enum.KeyCode (une des touches suffit à l'allumer) et `mouse` : bouton de souris (1 ou 2), tirés de
-- KeyBindings (#224, mêmes liaisons qu'InputModule) ; `label` : libellé fixe, sinon celui de la disposition du clavier.
-- `full` : l'entrée n'apparaît qu'en mode « full » ; le mode « simple » garde les directions et le saut.
-- `pad` : bouton de manette de l'action (KeyBindings.GAMEPAD ou GAMEPAD_BUTTONS, #276), nil pour une direction (stick).
export type KeyDisplayEntry = {
	id: string,
	keys: { string }?,
	mouse: number?,
	pad: string?,
	label: string?,
	col: number,
	row: number,
	width: number,
	full: boolean,
}

-- Disposition de la grille : `id` est une action de KeyBindings.KEYS ou KeyBindings.MOUSE.
-- stylua: ignore
local KEY_DISPLAY_LAYOUT = {
	{ id = "forward",                     col = 1, row = 0, width = 1, full = false },
	{ id = "left",                        col = 0, row = 1, width = 1, full = false },
	{ id = "back",                        col = 1, row = 1, width = 1, full = false },
	{ id = "right",                       col = 2, row = 1, width = 1, full = false },
	{ id = "jump",    label = "ESPACE",   col = 0, row = 2, width = 3, full = false },
	{ id = "fire",    label = "M1",       col = 4, row = 0, width = 1, full = true },
	{ id = "aim",     label = "M2",       col = 5, row = 0, width = 1, full = true },
	{ id = "inspect",                     col = 4, row = 1, width = 1, full = true },
	{ id = "crouch",  label = "CTRL",     col = 4, row = 2, width = 1, full = true },
	{ id = "walk",    label = "MAJ",      col = 5, row = 2, width = 1, full = true },
} :: { { id: string, label: string?, col: number, row: number, width: number, full: boolean } }

-- Flèches du stick gauche à la place des directions quand l'affichage suit la manette (#276)
local STICK_ARROWS = { forward = "▲", left = "◀", back = "▼", right = "▶" }

-- Cette méthode permet de trouver le bouton de manette d'une action de l'affichage des touches lorsque la grille est
-- listée : bouton d'action (KeyBindings.GAMEPAD), sinon tir ou visée (GAMEPAD_BUTTONS) ; nil pour une direction.
local function padOf(id: string): string?
	local buttons = (KeyBindings.GAMEPAD :: any)[id]
	if buttons then
		return buttons[1]
	end
	if id == "fire" or id == "aim" then
		return (KeyBindings.GAMEPAD_BUTTONS :: any)[id]
	end
	return nil
end

-- Cette méthode permet de donner le libellé d'une touche quand l'affichage suit la manette (#276) : flèche du stick pour
-- une direction, sinon le bouton (A, B, LT, L3…).
function HUDRules.gamepadLabel(entry: KeyDisplayEntry): string
	local arrow = (STICK_ARROWS :: any)[entry.id]
	if arrow then
		return arrow
	end
	return if entry.pad then KeyBindings.gamepadText(entry.pad) else ""
end

-- Cette méthode permet de lister les touches à afficher lorsque le mode d'affichage des touches est appliqué : aucune en
-- « off », directions et saut en « simple », toutes (accroupi, marche lente, tir, visée, inspection) en « full » ;
-- les touches et boutons de chaque entrée viennent de KeyBindings.
function HUDRules.keyDisplayEntries(mode: string): { KeyDisplayEntry }
	local result = {}
	if mode ~= "simple" and mode ~= "full" then
		return result
	end
	for _, slot in KEY_DISPLAY_LAYOUT do
		if mode == "full" or not slot.full then
			table.insert(result, {
				id = slot.id,
				keys = (KeyBindings.KEYS :: any)[slot.id],
				mouse = (KeyBindings.MOUSE :: any)[slot.id],
				pad = padOf(slot.id),
				label = slot.label,
				col = slot.col,
				row = slot.row,
				width = slot.width,
				full = slot.full,
			})
		end
	end
	return result
end

-- Cette méthode permet de choisir le mode d'affichage des touches appliqué lorsque le réglage ou l'état débutant changent
-- (#291) : « full » pour un débutant (BeginnerRules.isBeginner), quel que soit son réglage, sinon le réglage du joueur.
function HUDRules.keyDisplayMode(setting: string, beginner: boolean): string
	return if beginner then "full" else setting
end

-- Cette méthode permet de savoir si l'affichage des touches est montré lorsque le réglage ou l'état du HUD changent : mode
-- actif, HUD de jeu visible (donc ni menu, ni mort, ni résultat), menu en partie fermé, HUD non masqué par le joueur
-- ni effacé par la lunette (hudMasked).
function HUDRules.keyDisplayVisible(hud: HUDSnapshot, mode: string): boolean
	return (mode == "simple" or mode == "full")
		and HUDRules.gameHudVisible(hud.gameState)
		and not hud.menuOpen
		and not HUDRules.hudMasked(hud)
end

-- Affichage des touches : côté d'une touche et écart entre deux (px), marge au bas de l'écran
HUDRules.KEY_DISPLAY_KEY = 40
HUDRules.KEY_DISPLAY_GAP = 4
HUDRules.KEY_DISPLAY_BOTTOM = 40

-- Mini-clavier 3D de l'affichage des touches (#406), vu de face et plongeant, caméra quasi orthographique ; dans sa
-- scène, un stud vaut un pas de grille (touche + écart). `pitch` : plongée (degrés) ; `scale` : px à l'écran par px de
-- grille ; `plateMargin`, `plateHeight` : plaque sous les touches (studs) ; `capHeight` : hauteur d'une touche au repos
-- (studs) ; `pad` : marge autour du clavier projeté (px).
HUDRules.KEY_DISPLAY_VIEW =
	table.freeze({ pitch = 58, scale = 1, plateMargin = 0.16, plateHeight = 0.24, capHeight = 0.4, pad = 4 })

-- Cette méthode permet de mesurer le mini-clavier 3D d'une liste de touches projeté à l'écran (largeur, hauteur en px)
-- lorsqu'il est construit : plaque comprise, vue plongeante de KEY_DISPLAY_VIEW.
function HUDRules.keyDisplayFootprint(entries: { KeyDisplayEntry }): (number, number)
	if #entries == 0 then
		return 0, 0
	end
	local columns, rows = 0, 0
	for _, entry in entries do
		columns = math.max(columns, entry.col + entry.width)
		rows = math.max(rows, entry.row + 1)
	end
	local view = HUDRules.KEY_DISPLAY_VIEW
	local step = HUDRules.KEY_DISPLAY_KEY + HUDRules.KEY_DISPLAY_GAP
	local gap = HUDRules.KEY_DISPLAY_GAP / step
	local pxPerStud = step * view.scale
	local pitch = math.rad(view.pitch)
	local width = columns - gap + 2 * view.plateMargin
	local depth = rows - gap + 2 * view.plateMargin
	local height = depth * math.sin(pitch) + (view.capHeight + view.plateHeight) * math.cos(pitch)
	return math.ceil(width * pxPerStud) + 2 * view.pad, math.ceil(height * pxPerStud) + 2 * view.pad
end

-- Cette méthode permet de mesurer l'affichage des touches d'un mode (largeur, hauteur en px) lorsque le mode change.
function HUDRules.keyDisplayGridSize(mode: string): (number, number)
	return HUDRules.keyDisplayFootprint(HUDRules.keyDisplayEntries(mode))
end

-- Cette méthode permet de savoir si le timer du round passe au-dessus du voile du menu en partie (#220) lorsque l'état du
-- HUD change : menu ouvert (Réglages compris), vivant ou mort, la partie continuant derrière ; sinon il reste dans le HUD.
function HUDRules.roundTimerOverMenu(hud: HUDSnapshot): boolean
	return hud.menuOpen
end

-- Cette méthode permet de savoir si le compteur de vitesse passe au-dessus du menu en partie lorsque l'état du HUD
-- change : seulement sur l'accueil du menu (maquette L-Pause, posé sur la colonne), pas sous ses Réglages.
function HUDRules.speedOverMenu(hud: HUDSnapshot): boolean
	return hud.menuOpen and hud.menuView ~= "settings"
end

-- Cette méthode permet de savoir si le kill feed est affiché lorsque l'état client change : en partie, vivant ou mort
-- (le joueur tué y voit sa propre ligne), pas au menu ni au résultat.
function HUDRules.killFeedVisible(state: string): boolean
	return state == "IN_ROUND" or state == "DEAD"
end

-- Kill feed (#102) : lignes affichées au plus, durée d'affichage d'une ligne (s)
HUDRules.KILL_FEED_MAX = 4
HUDRules.KILL_FEED_DURATION = 5

export type KillFeedEntry = {
	killer: string?, -- nil : mort sans tueur (chute)
	killerIsBot: boolean?,
	victim: string,
	victimIsBot: boolean?,
	weapon: string?,
	headshot: boolean,
	mine: boolean, -- le joueur local est le tueur ou la victime
	killerIsMe: boolean?, -- le tueur est le joueur local (son nom s'écrit en jaune)
	victimIsMe: boolean?,
	at: number,
}

-- Morceau d'une ligne du kill feed, de gauche à droite : un nom (tueur ou victime) ou le détail (arme, CHUTE)
export type KillFeedPart = {
	kind: "name" | "detail",
	text: string,
	isBot: boolean?,
	isMe: boolean?,
	role: "killer" | "victim" | "detail",
	headshot: boolean?,
}

-- Cette méthode permet de donner les morceaux d'une ligne du kill feed dans l'ordre de lecture lorsqu'elle est construite
-- (charte Podium, maquette G-HUD) : tueur, arme (icône du tir à la tête après), victime ; mort sans tueur : victime puis
-- « CHUTE ».
function HUDRules.killFeedParts(entry: KillFeedEntry): { KillFeedPart }
	local detail, headshot = HUDRules.killDetail(entry.killer, entry.weapon, entry.headshot)
	local victim: KillFeedPart =
		{ kind = "name", text = entry.victim, isBot = entry.victimIsBot, isMe = entry.victimIsMe, role = "victim" }
	local detailPart: KillFeedPart = { kind = "detail", text = detail, role = "detail", headshot = headshot }
	if not entry.killer then
		return { victim, detailPart }
	end
	local killer: KillFeedPart =
		{ kind = "name", text = entry.killer, isBot = entry.killerIsBot, isMe = entry.killerIsMe, role = "killer" }
	if detail == "" and not headshot then
		return { killer, victim }
	end
	return { killer, detailPart, victim }
end

-- Cette méthode permet d'échapper un nom de joueur ou de bot avant de l'insérer dans un texte RichText.
function HUDRules.escapeRichText(text: string): string
	return (string.gsub(string.gsub(string.gsub(text, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"))
end

-- Mort annoncée par le serveur (PlayerDied), lue sans Player : un bot n'en a pas (#137)
export type Death = {
	victimId: number,
	victim: string,
	victimIsBot: boolean,
	killerId: number?,
	killer: string?, -- nil : mort sans tueur (chute) ou tueur parti
	killerIsBot: boolean,
	weapon: string?,
	headshot: boolean,
	direction: Vector3?,
	mine: boolean, -- le joueur local est le tueur ou la victime
}

-- Cette méthode permet de lire une annonce de mort (PlayerDied) lorsqu'elle arrive du serveur : nil si elle est mal
-- formée ; les noms viennent de l'annonce, le joueur local se reconnaît à son UserId.
function HUDRules.readDeath(data: any, localUserId: number): Death?
	if type(data) ~= "table" or type(data.victimId) ~= "number" or type(data.victimName) ~= "string" then
		return nil
	end
	local killerId = if type(data.killerId) == "number" then data.killerId else nil
	local killer = if killerId and type(data.killerName) == "string" then data.killerName else nil
	return {
		victimId = data.victimId,
		victim = data.victimName,
		victimIsBot = data.victimIsBot == true,
		killerId = if killer then killerId else nil,
		killer = killer,
		killerIsBot = killer ~= nil and data.killerIsBot == true,
		weapon = if type(data.weapon) == "string" then data.weapon else nil,
		headshot = data.headshot == true,
		direction = if typeof(data.direction) == "Vector3" then data.direction else nil,
		mine = data.victimId == localUserId or (killer ~= nil and killerId == localUserId),
	}
end

-- Cette méthode permet de décrire l'arme d'une ligne de kill feed ou de l'écran de mort lorsqu'une mort arrive :
-- libellé de l'arme (« CHUTE » sans tueur), puis vrai s'il faut l'icône du tir à la tête (#365), qui remplace « TÊTE ».
function HUDRules.killDetail(killer: string?, weapon: string?, headshot: boolean): (string, boolean)
	if not killer then
		return "CHUTE", false
	end
	return if weapon then HUDRules.weaponLabel(weapon) else "", headshot
end

-- Cette méthode permet d'ajouter une ligne au kill feed lorsqu'une mort arrive : plus récente en premier, les lignes
-- expirées et celles au-delà de KILL_FEED_MAX sont retirées.
function HUDRules.pushKillFeed(entries: { KillFeedEntry }, entry: KillFeedEntry, now: number): { KillFeedEntry }
	local result = { entry }
	for _, existing in HUDRules.pruneKillFeed(entries, now) do
		if #result >= HUDRules.KILL_FEED_MAX then
			break
		end
		table.insert(result, existing)
	end
	return result
end

-- Cette méthode permet de retirer les lignes du kill feed affichées depuis plus de KILL_FEED_DURATION lorsque le feed
-- est rafraîchi.
function HUDRules.pruneKillFeed(entries: { KillFeedEntry }, now: number): { KillFeedEntry }
	local result = {}
	for _, entry in entries do
		if now - entry.at < HUDRules.KILL_FEED_DURATION then
			table.insert(result, entry)
		end
	end
	return result
end

-- Cette méthode permet de savoir si le résultat de round doit être affiché lorsque RoundResult arrive : seulement si le
-- joueur est en partie (IN_ROUND ou DEAD), sinon l'état bloquerait en RESULT au menu ou pendant le spawn (#110).
function HUDRules.acceptsRoundResult(state: string): boolean
	return state == "IN_ROUND" or state == "DEAD"
end

-- Écran de fin de manche (#295) : lignes du podium, titres sans vainqueur
HUDRules.PODIUM_SIZE = 3
HUDRules.RESULT_TIE = "ÉGALITÉ"
HUDRules.RESULT_NONE = "AUCUN VAINQUEUR"

-- Ligne de l'écran de fin : rang dans le classement (tri de sortScores), score, joueur local ou non
export type ResultRow = { rank: number, score: Score, isMe: boolean }

-- Contenu de l'écran de fin : titre (vainqueur en majuscules, égalité ou aucun vainqueur), sous-titre, vainqueur désigné
-- (sinon le premier du podium n'est pas mis en avant), victoire du joueur local, podium, et ligne du joueur local quand
-- il n'est pas sur le podium (nil sinon, ou s'il n'a pas joué)
export type RoundResultView = {
	title: string,
	subtitle: string,
	hasWinner: boolean,
	meWins: boolean,
	podium: { ResultRow },
	me: ResultRow?,
	winner: ResultRow?, -- ligne du vainqueur désigné (nil : égalité ou aucun vainqueur)
}

-- Cette méthode permet de lire les scores d'un résultat de manche lorsqu'il arrive du serveur : entrées mal formées
-- écartées, drapeau bot ramené à un booléen (le préfixe BOT est posé à l'affichage).
local function readResultScores(data: any): { Score }
	local scores: { Score } = {}
	if type(data) ~= "table" or type(data.scores) ~= "table" then
		return scores
	end
	for _, entry in data.scores do
		if
			type(entry) == "table"
			and type(entry.id) == "number"
			and type(entry.name) == "string"
			and type(entry.kills) == "number"
			and type(entry.deaths) == "number"
		then
			table.insert(scores, {
				id = entry.id,
				name = entry.name,
				isBot = entry.isBot == true,
				kills = entry.kills,
				deaths = entry.deaths,
			})
		end
	end
	return scores
end

-- Cette méthode permet de composer l'écran de fin de manche lorsque RoundResult arrive : podium des PODIUM_SIZE premiers et
-- ligne du joueur local hors podium (même tri que le classement de Tab), nom du vainqueur résolu par son id dans les scores.
function HUDRules.readRoundResult(data: any, localUserId: number): RoundResultView
	local sorted = HUDRules.sortScores(readResultScores(data))
	local podium: { ResultRow } = {}
	local me: ResultRow? = nil
	local winner: ResultRow? = nil
	local winnerId = if type(data) == "table" and data.outcome == "winner" then data.winnerId else nil
	for i, score in sorted do
		local row = { rank = i, score = score, isMe = not score.isBot and score.id == localUserId }
		if i <= HUDRules.PODIUM_SIZE then
			table.insert(podium, row)
		elseif row.isMe then
			me = row
		end
		if winnerId ~= nil and score.id == winnerId then
			winner = row
		end
	end

	local view: RoundResultView = {
		title = HUDRules.RESULT_NONE,
		subtitle = "",
		hasWinner = false,
		meWins = false,
		podium = podium,
		me = me,
		winner = winner,
	}
	if winner then
		view.title = string.upper(ParticipantRules.displayName(winner.score.name, winner.score.isBot))
		view.hasWinner = true
		view.meWins = winner.isMe
		view.subtitle = if winner.isMe then "TU REMPORTES LE ROUND" else "REMPORTE LE ROUND"
	elseif type(data) == "table" and data.outcome == "tie" then
		view.title = HUDRules.RESULT_TIE
	end
	return view
end

-- Cette méthode permet de composer le nom de la map annoncée par le bandeau de fin (#594) lorsqu'il s'affiche : nom de
-- la map suivante en majuscules, nil si elle n'est pas connue ou si la map ne change pas.
function HUDRules.nextMapName(nextName: any, currentName: any): string?
	if type(nextName) ~= "string" or nextName == "" or nextName == currentName then
		return nil
	end
	return string.upper(nextName)
end

-- Cette méthode permet de savoir quel nom de map afficher lorsque le joueur entre dans une manche (#594) : la map jouée
-- en majuscules si elle diffère de la dernière annoncée à ce joueur (première manche comprise), nil sinon.
function HUDRules.mapTitle(activeName: any, lastShown: string?): string?
	if type(activeName) ~= "string" or activeName == "" or activeName == lastShown then
		return nil
	end
	return string.upper(activeName)
end

-- Échelle du HUD (#282) : taille plancher d'un texte à l'écran, en px réels. Juste sous le plus petit texte de bord du
-- HUD à 100 % au plus petit écran (13 px x échelle d'écran 0,75 = 9,75 px) : à 100 % rien ne bouge, à 50 % les textes
-- s'arrêtent à 9 px au lieu de descendre à 4,9 px.
HUDRules.HUD_TEXT_FLOOR = 9
-- Secondes d'attente au plus des réglages sauvegardés avant d'afficher le HUD à l'échelle par défaut
HUDRules.HUD_SETTINGS_TIMEOUT = 3

-- Cette méthode permet de donner la taille d'un texte du HUD (px du repère de son cadre) lorsque son cadre est réduit
-- à `scale` : la taille de base, sauf si elle ferait moins de `floor` px à l'écran (HUD_TEXT_FLOOR par défaut).
function HUDRules.flooredTextSize(base: number, scale: number, floor: number?): number
	local minimum = floor or HUDRules.HUD_TEXT_FLOOR
	if scale <= 0 or base * scale >= minimum then
		return base
	end
	return math.ceil(minimum / scale)
end

-- Cette méthode permet d'écrire une valeur en pourcents entiers (« 50 % ») lorsqu'un curseur en pourcents l'affiche.
function HUDRules.percentText(value: number): string
	return string.format("%d %%", math.round(value))
end

-- Cette méthode permet de relire une valeur saisie dans un curseur en pourcents lorsque le joueur la tape, avec ou sans
-- « % » et espaces ; nil si ce n'est pas un nombre.
function HUDRules.parsePercent(text: string): number?
	return tonumber((string.gsub(text, "[%s%%]", "")))
end

return HUDRules
