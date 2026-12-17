-- Règles pures de l'écran Infos (#290) : composition des textes qui citent des touches, sans Instance ni service ; aussi
-- les conseils de l'écran de mort des débutants (#291, deathTips).
-- Les touches viennent de KeyBindings via les entrées de HUDRules.keyDisplayEntries (une seule liste d'actions) et des
-- réglages du joueur ; le libellé de chaque touche est celui de `keyText` (LocalSettings.keyText, disposition du clavier).
-- Testées sous Lune (tests/specs/InfosRules.spec.luau).
-- Les textes sont rendus en français, sous forme de gabarits `{nom}` accompagnés de leurs arguments (touches) : l'écran
-- les traduit à l'affichage (InfosContext.text / InfosContext.apply, #518), les règles ne connaissent pas la langue.
local InfosRules = {}

-- Entrée de HUDRules.keyDisplayEntries (seuls les champs lus ici)
export type Entry = {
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

-- Contexte de composition : entrées d'actions (mode « full »), libellé d'une touche, touche du menu, réglages d'armes,
-- auto-bhop réglé (légende de la démo de bhop ; absent : activé, la valeur par défaut)
export type Context = {
	entries: { Entry },
	keyText: (keyName: string) -> string,
	menuKey: string,
	slotKeys: { string },
	defaultSlotKeys: { string },
	wheel: string,
	autoBhop: boolean?,
	-- touche qui masque le HUD en partie (réglage `hudKey`) ; absente : pas de ligne
	hudKey: string?,
	-- nombre d'armes équipées : la case « changer d'arme » s'arrête à la dernière (absent : toutes les touches)
	slotCount: number?,
}

-- Ligne « touche → action » : `key` et `action` sont des textes français (`key` : gabarit `{nom}` + `keyArgs` pour un
-- bouton de souris numéroté ; une lettre de touche reste telle quelle à la traduction)
export type KeyRow = { key: string, keyArgs: { [string]: any }?, action: string }

-- Description courte de chaque action de la grille (sources/Infos.dc.html ; les quatre directions tiennent sur une
-- case « Se déplacer »)
local ACTION_TEXT = {
	jump = "Sauter / bhop",
	crouch = "S'accroupir",
	walk = "Marche lente",
	fire = "Tirer",
	aim = "Lunette, ou estoc au couteau",
	inspect = "Inspecter l'arme",
}

-- Grille de COMMANDES (#772, étape 4) : deux colonnes de six cases, sans défilement, ordre de la maquette. Colonne de
-- gauche (cases 1 à 6) puis colonne de droite (7 à 12)
InfosRules.GRID_ROWS = 6
InfosRules.GRID_ORDER = {
	"move",
	"jump",
	"crouch",
	"walk",
	"fire",
	"aim",
	"inspect",
	"slots",
	"wheel",
	"hud",
	"scoreboard",
	"menu",
}

-- Libellés des touches à nom (maquette : casse de phrase) ; une lettre reste telle qu'imprimée sur le clavier
local KEY_NAMES = { ESPACE = "Espace", CTRL = "Ctrl", MAJ = "Maj" }
local MOUSE_LABELS = { [1] = "Clic gauche", [2] = "Clic droit" }

-- Touche affichée du classement : Tab est fixé par Roblox (liste des joueurs), pas par KeyBindings
local SCOREBOARD_LABEL = "Tab"
local WHEEL_LABEL = "Molette"

-- Cette méthode permet de retrouver une entrée d'action lorsqu'une ligne est composée.
local function entryOf(entries: { Entry }, id: string): Entry?
	for _, entry in entries do
		if entry.id == id then
			return entry
		end
	end
	return nil
end

-- Cette méthode permet de donner le libellé de la première touche d'une action lorsqu'un texte la cite (AZERTY : Q pour
-- la touche « gauche ») ; ne lit que les entrées et `keyText`, communs à Context et TipContext.
local function actionKey(ctx: { entries: { Entry }, keyText: (keyName: string) -> string }, id: string): string
	local entry = entryOf(ctx.entries, id)
	local name = entry and entry.keys and entry.keys[1]
	return name and ctx.keyText(name) or "?"
end

-- Cette méthode permet de donner le libellé du saut (fixe, ESPACE, sinon la touche du clavier du joueur) lorsqu'un
-- texte de bhop est composé.
local function jumpLabel(ctx: { entries: { Entry }, keyText: (keyName: string) -> string }): string
	local entry = entryOf(ctx.entries, "jump")
	return if entry and entry.label then entry.label else actionKey(ctx, "jump")
end

-- Cette méthode permet d'écrire une touche à nom dans la casse des pages refaites (« Espace », « Ctrl », « Maj »)
-- lorsqu'une page de la refonte la cite ; une lettre ou un chiffre reste tel quel.
function InfosRules.keyName(label: string): string
	return KEY_NAMES[label] or label
end

-- Cette méthode permet de donner le libellé d'une entrée d'action lorsqu'une case de COMMANDES est composée : bouton de
-- souris, libellé fixe (Espace, Ctrl, Maj), sinon la touche telle qu'imprimée sur le clavier du joueur ; le deuxième
-- résultat donne les arguments d'un libellé à gabarit (« Souris {n} »).
local function entryLabel(ctx: Context, entry: Entry): (string, { [string]: any }?)
	if entry.mouse then
		local known = MOUSE_LABELS[entry.mouse]
		if known then
			return known, nil
		end
		return "Souris {n}", { n = entry.mouse }
	end
	if entry.label then
		return InfosRules.keyName(entry.label), nil
	end
	return actionKey(ctx, entry.id), nil
end

-- Cette méthode permet de composer les touches des armes lorsque la case « changer d'arme » est affichée : « 1 – 2 »
-- pour les touches par défaut (jusqu'à la dernière arme équipée, `slotCount`), sinon la liste réglée par le joueur
-- (Réglages > Touches).
local function slotKeysLabel(ctx: Context): string
	local count = math.min(#ctx.slotKeys, ctx.slotCount or #ctx.slotKeys)
	local texts = {}
	for i = 1, count do
		table.insert(texts, ctx.keyText(ctx.slotKeys[i]))
	end
	local isDefault = true
	for i = 1, count do
		if ctx.slotKeys[i] ~= ctx.defaultSlotKeys[i] then
			isDefault = false
		end
	end
	if isDefault and #texts > 1 then
		return texts[1] .. " – " .. texts[#texts]
	end
	return #texts > 0 and table.concat(texts, " ") or "?"
end

-- Cette méthode permet de composer la case d'une action de la grille lorsqu'elle est remplie ; nil : case vide (action
-- absente, molette coupée, pas de touche du HUD).
local function gridCell(ctx: Context, id: string): KeyRow?
	if id == "move" then
		local move = {}
		for _, direction in { "forward", "left", "back", "right" } do
			table.insert(move, actionKey(ctx, direction))
		end
		return { key = table.concat(move, " "), action = "Se déplacer" }
	elseif id == "slots" then
		return { key = slotKeysLabel(ctx), action = "Changer d'arme" }
	elseif id == "wheel" then
		return if ctx.wheel ~= "off" then { key = WHEEL_LABEL, action = "Changer d'arme" } else nil
	elseif id == "hud" then
		return if ctx.hudKey then { key = ctx.keyText(ctx.hudKey), action = "Masquer ou afficher le HUD" } else nil
	elseif id == "scoreboard" then
		-- « Classement et missions » sur la maquette : missions absentes tant que #731 n'est pas fait
		return { key = SCOREBOARD_LABEL, action = "Classement" }
	elseif id == "menu" then
		return { key = ctx.keyText(ctx.menuKey), action = "Menu en partie" }
	end
	local entry = entryOf(ctx.entries, id)
	if not entry then
		return nil
	end
	local key, keyArgs = entryLabel(ctx, entry)
	return { key = key, keyArgs = keyArgs, action = ACTION_TEXT[id] }
end

-- Cette méthode permet de composer la grille de COMMANDES (deux colonnes de six, ordre de InfosRules.GRID_ORDER)
-- lorsque l'écran Infos s'ouvre ou que les réglages changent : case n = rang n de GRID_ORDER, nil si elle reste vide
-- (la grille ne se décale pas).
function InfosRules.commandGrid(ctx: Context): { [number]: KeyRow }
	local cells: { [number]: KeyRow } = {}
	for index, id in InfosRules.GRID_ORDER do
		local cell = gridCell(ctx, id)
		if cell then
			cells[index] = cell
		end
	end
	return cells
end

-- Démo rejouée de l'écran Apprendre (#285) : `id` nomme le module de données (ui/DemoClips), `title` le sélecteur,
-- `caption` le geste en une ligne, posé sur le clip (gabarit français `{nom}` rempli par `captionArgs`, les touches)
export type DemoClip = { id: string, title: string, caption: string, captionArgs: { [string]: any } }

-- Cette méthode permet de composer les démos de l'écran Apprendre et leurs légendes lorsqu'il s'ouvre,
-- touches telles qu'imprimées sur le clavier du joueur ; plusieurs démos donnent un sélecteur, une seule n'en a pas.
-- Une seule pour l'instant (Dizzy n'a pas de rampe assez longue pour le surf ni l'enchaînement) : bhop et air strafe,
-- jouée avec l'auto-bhop (saut tenu) ; sans auto-bhop, la légende dit d'appuyer à chaque atterrissage.
function InfosRules.demoClips(ctx: Context): { DemoClip }
	local left, right, forward = actionKey(ctx, "left"), actionKey(ctx, "right"), actionKey(ctx, "forward")
	local caption = if ctx.autoBhop == false
		then "Appuie sur {jump} à chaque atterrissage (démo en auto-bhop), puis en l'air {left} en tournant la souris à gauche, {right} à droite, sans {forward}."
		else "Garde {jump} (auto-bhop), puis en l'air {left} en tournant la souris à gauche, {right} à droite, sans {forward}."
	return {
		{
			id = "bhop",
			title = "BHOP",
			caption = caption,
			-- Touche à nom dans la casse de la page refaite (« Garde Espace », image Apprendre.png)
			captionArgs = {
				jump = InfosRules.keyName(jumpLabel(ctx)),
				left = left,
				right = right,
				forward = forward,
			},
		},
	}
end

-- Contexte des conseils de l'écran de mort (#291) : entrées d'actions, libellé d'une touche, auto-bhop réglé (le conseil
-- de bhop en dépend)
export type TipContext = {
	entries: { Entry },
	keyText: (keyName: string) -> string,
	autoBhop: boolean,
}

-- Conseil de l'écran de mort : thème (affiché en gras, os) et phrase, en français : `text` est un gabarit `{nom}` rempli
-- par `args` (les touches), traduit à l'affichage
export type Tip = { topic: string, text: string, args: { [string]: any } }

-- Cette méthode permet de composer les conseils de l'écran de mort d'un débutant (#291) lorsqu'un conseil est choisi :
-- surf, bhop (selon l'auto-bhop) et air strafe, touches telles qu'imprimées sur le clavier du joueur (touche à nom en
-- casse de phrase : « Espace »). Bhop et air strafe renvoient à leur démo (#285, onglet Apprendre du menu) : « Démo :
-- Apprendre. » en fin de phrase. Casse de la refonte (#772 étape 5, décision de l'utilisateur : mêmes phrases).
function InfosRules.deathTips(ctx: TipContext): { Tip }
	local left, right, forward = actionKey(ctx, "left"), actionKey(ctx, "right"), actionKey(ctx, "forward")
	local jump = InfosRules.keyName(jumpLabel(ctx))
	local bhop = if ctx.autoBhop ~= false
		then "garde {jump} enfoncé, tu ressautes dès que tu touches le sol. Démo : Apprendre."
		else "appuie sur {jump} à chaque fois que tu touches le sol. Démo : Apprendre."
	local args = { jump = jump, left = left, right = right, forward = forward }
	return {
		{
			topic = "Surf",
			text = "maintiens {left} ou {right} contre la rampe, ne touche jamais à {forward}.",
			args = args,
		},
		{ topic = "Bhop", text = bhop, args = args },
		{
			topic = "Air strafe",
			text = "en l'air, tiens {left} en tournant la souris à gauche, {right} à droite. Démo : Apprendre.",
			args = args,
		},
	}
end

return InfosRules
