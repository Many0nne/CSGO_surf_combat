-- Règles pures de l'écran de chargement (#480, charte Podium #792 : maquette V-Chargement), sans Instance ni service :
-- quand lever l'écran du lancement, quel libellé montrer, mise à l'échelle et tailles de texte, barre d'attente, et
-- apparence copiée de UITheme. Testées sous Lune (tests/specs/LoadingRules.spec.luau).
--
-- Dans ReplicatedFirst : l'écran se construit avant que ReplicatedStorage soit répliqué, il ne peut lire ni UITheme ni
-- PodiumRules. Ses couleurs, polices et cotes en sont copiées ici ; le test vérifie qu'elles les suivent.
local LoadingRules = {}

-- Libellés de la pastille jaune : lancement, départ vers l'entraînement, départ vers un serveur public, entrée en
-- partie (volets de Transition)
LoadingRules.INITIAL_LABEL = "CHARGEMENT"
LoadingRules.JOIN_LABEL = "ENTRAÎNEMENT"
LoadingRules.LEAVE_LABEL = "RETOUR EN PARTIE"
-- Départ vers le serveur d'un ami (REJOINDRE du lobby, #523 ; PartyService : { partyHost = id })
LoadingRules.FOLLOW_LABEL = "REJOINDRE UN AMI"
LoadingRules.DEPLOY_LABEL = "DÉPLOIEMENT"
-- Titre et ligne d'infos tant que la map n'est pas connue (mots du lobby et du HUD), titre de la carte du conseil
LoadingRules.GAME_TITLE = "SURF FFA"
LoadingRules.GAME_INFO = "FREE FOR ALL"
LoadingRules.TIP_TITLE = "ASTUCE"

-- Traduction anglaise des libellés (#518). L'écran tourne avant que ReplicatedStorage soit répliqué : il ne peut pas
-- lire Locale, il garde sa petite table ici (les mêmes textes sont dans Locale/en/Menu : le test de LoadingRules
-- vérifie que les deux disent la même chose). Les libellés ci-dessus sont les clés françaises.
LoadingRules.EN = {
	["CHARGEMENT"] = "LOADING",
	["ENTRAÎNEMENT"] = "TRAINING",
	["RETOUR EN PARTIE"] = "BACK TO GAME",
	["REJOINDRE UN AMI"] = "JOINING A FRIEND",
	["DÉPLOIEMENT"] = "DEPLOYING",
	["SURF FFA"] = "SURF FFA",
	["FREE FOR ALL"] = "FREE FOR ALL",
	["ASTUCE"] = "TIP",
} :: { [string]: string }

-- Vignettes des maps (vue aérienne, assets/ui/maps/<map>.png, 480 x 270, publiées en Decal ; ci-dessous l'id de
-- l'image de chaque Decal), aussi lues par le vote de fin de manche (MapVotePanel). Decals : Dizzy 101988178960608,
-- Radoub 88483088663529, Ski2 135544857653739
LoadingRules.THUMBNAILS = {
	Dizzy = "rbxassetid://136917848458924",
	Radoub = "rbxassetid://71843602386314",
	Ski2 = "rbxassetid://101461123030398",
} :: { [string]: string }

-- Durée (s) au plus courte de l'écran du lancement : levé plus tôt, il clignoterait (playtest Studio, jeu en cache)
LoadingRules.MIN_SHOWN = 0.8
-- Durée (s) au plus longue de l'écran du lancement : passé ce délai il se lève même si le menu n'est pas prêt, pour
-- qu'un module en échec ou une connexion lente ne laisse jamais le joueur devant un écran figé
LoadingRules.MAX_WAIT = 30
-- Délai (s) au bout duquel l'écran d'une téléportation sans suite se rouvre sur le menu (même délai que celui de
-- TrainingService pour une demande en cours)
LoadingRules.COVER_TIMEOUT = 30

-- Apparence copiée de UITheme.Podium (charte Podium) : couleurs, polices, échelle et conversion des tailles de texte ;
-- durée des fondus = Motion.Shutter (celle des anciens volets : le temps avant jeu ne change pas)
-- stylua: ignore start
LoadingRules.INK          = Color3.fromRGB(15, 16, 21)
LoadingRules.CARD         = Color3.fromRGB(23, 25, 31)
LoadingRules.TEXT         = Color3.fromRGB(255, 255, 255)
LoadingRules.TEXT2        = Color3.fromRGB(163, 168, 179)
LoadingRules.SIGNAL       = Color3.fromRGB(255, 214, 10)
LoadingRules.SLAB         = Color3.fromRGB(31, 79, 224) -- P.Slab.Home (« Chargement » du LISEZMOI)
LoadingRules.SHUTTER_TIME = 0.45
LoadingRules.FONT_FAMILY  = "rbxasset://fonts/families/Oswald.json"
LoadingRules.BODY_FAMILY  = "rbxasset://fonts/families/RobotoCondensed.json"
LoadingRules.WIDTH        = 1920
LoadingRules.HEIGHT       = 1080
LoadingRules.SKEW         = 12
LoadingRules.CSS_FACTOR   = { display = 1.45, body = 1.13 }
LoadingRules.MAX_TEXT     = 100
LoadingRules.MIN_TEXT     = 16
LoadingRules.FLOOR_SCALE  = 0.7
-- stylua: ignore end

-- Barre d'attente : 10 segments (maquette), dont SWEEP_LIT allumés qui vont et viennent (pas de pourcentage : la
-- progression de Roblox avance mal, bloquée puis par sauts, cf. docs/ui.md)
LoadingRules.SEGMENTS = 10
LoadingRules.SWEEP_LIT = 3
LoadingRules.SWEEP_STEP = 0.09 -- s entre deux pas

-- Cette méthode permet de traduire un libellé français de l'écran lorsqu'il s'affiche : anglais sauf si la langue du
-- compte Roblox (`LocalizationService.RobloxLocaleId`, « fr-fr »…) est le français, même règle que
-- `Locale.fromLocaleId` ; les réglages du joueur ne sont pas encore connus à ce moment.
function LoadingRules.translate(label: string, localeId: any): string
	if type(localeId) == "string" and string.lower(string.sub(localeId, 1, 2)) == "fr" then
		return label
	end
	return LoadingRules.EN[label] or label
end

-- Cette méthode permet de savoir si l'écran du lancement peut se lever lorsqu'il vérifie l'état du client : jeu chargé
-- et menu prêt après la durée minimale, ou délai maximal dépassé quoi qu'il arrive.
function LoadingRules.shouldRelease(elapsed: number, loaded: boolean, ready: boolean): boolean
	if elapsed >= LoadingRules.MAX_WAIT then
		return true
	end
	return loaded and ready and elapsed >= LoadingRules.MIN_SHOWN
end

-- Cette méthode permet de choisir le libellé d'une téléportation lorsque le joueur la demande : vers l'entraînement, ou
-- de l'entraînement vers un serveur public.
function LoadingRules.teleportLabel(joining: boolean): string
	return if joining then LoadingRules.JOIN_LABEL else LoadingRules.LEAVE_LABEL
end

-- Cette méthode permet de choisir le libellé de l'écran à l'arrivée sur un serveur d'après les données de téléportation
-- (TrainingService : { training = boolean } ; PartyService : { partyHost = id }, #523) ; sans données valides
-- (lancement depuis le site), celui du chargement.
function LoadingRules.arrivalLabel(data: any): string
	if type(data) == "table" and type(data.partyHost) == "number" then
		return LoadingRules.FOLLOW_LABEL
	end
	if type(data) ~= "table" or type(data.training) ~= "boolean" then
		return LoadingRules.INITIAL_LABEL
	end
	return LoadingRules.teleportLabel(data.training)
end

-- Cette méthode permet de donner l'échelle de l'écran (1 à 1920 x 1080) lorsque la taille de la fenêtre change : fixée
-- par le côté le plus contraint, comme PodiumRules.scale.
function LoadingRules.scale(width: number, height: number): number
	if width <= 0 or height <= 0 then
		return 1
	end
	return math.min(width / LoadingRules.WIDTH, height / LoadingRules.HEIGHT)
end

-- Cette méthode permet de convertir une taille de la maquette (px CSS) en TextSize Roblox lorsqu'un texte de l'écran est
-- posé ou que l'échelle change, comme PodiumRules.textSize : plancher sous l'échelle 0,7, et au-delà du plafond de
-- TextSize le facteur d'agrandissement à confier à une UIScale.
function LoadingRules.textSize(css: number, kind: "display" | "body", scale: number?): (number, number)
	local s = scale or 1
	local floored = css
	if s < LoadingRules.FLOOR_SCALE and s > 0 then
		floored = math.max(css, LoadingRules.MIN_TEXT * LoadingRules.FLOOR_SCALE / s)
	end
	local size = floored * (LoadingRules.CSS_FACTOR[kind] or 1)
	if size <= LoadingRules.MAX_TEXT then
		return math.floor(size + 0.5), 1
	end
	return LoadingRules.MAX_TEXT, size / LoadingRules.MAX_TEXT
end

-- Cette méthode permet de donner le titre géant de l'écran lorsqu'il s'affiche : le nom de la map en majuscules, ou le
-- nom du jeu tant que la map n'est pas connue (gabarit français à traduire).
function LoadingRules.title(mapName: any): (string, boolean)
	if type(mapName) == "string" and mapName ~= "" then
		return string.upper(mapName), false
	end
	return LoadingRules.GAME_TITLE, true
end

-- Cette méthode permet de savoir quels segments de la barre d'attente sont allumés au pas `step` (0, 1, 2…) lorsque
-- la barre avance : SWEEP_LIT segments contigus qui vont d'un bord à l'autre puis reviennent ; renvoie l'indice du
-- premier allumé (1 à SEGMENTS - SWEEP_LIT + 1).
function LoadingRules.sweepStart(step: number): number
	local span = LoadingRules.SEGMENTS - LoadingRules.SWEEP_LIT
	if span <= 0 then
		return 1
	end
	local phase = math.floor(step) % (2 * span)
	return (if phase <= span then phase else 2 * span - phase) + 1
end

return LoadingRules
