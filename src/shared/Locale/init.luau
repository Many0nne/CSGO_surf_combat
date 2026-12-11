-- Langue du jeu (#518) : français (langue d'écriture du code) ou anglais. Le texte français sert de clé : les écrans
-- passent leurs libellés français à `Locale.t` / `Locale.apply`, et les tables de `en/` donnent leur traduction.
-- Paramètres dans le texte entre accolades : `Locale.t("ARME {n}", { n = 2 })`. Un texte sans traduction reste tel quel
-- (noms propres, nombres) ; tests/specs/Locale.spec.luau vérifie qu'aucun texte affiché n'est resté sans traduction.
-- Changer de langue (`Locale.setLanguage`) réécrit tous les textes posés par `Locale.apply`/`Locale.bind` et prévient
-- les abonnés de `Locale.onChanged` : tous les écrans basculent sans relancer le jeu.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocaleFolder = ReplicatedStorage.Shared.Locale

export type Language = "fr" | "en"

local Locale = {}

-- Langues proposées dans les réglages, dans l'ordre du choix ; défaut hors compte français : anglais
Locale.LANGUAGES = { "fr", "en" } :: { Language }
Locale.DEFAULT = "en" :: Language
-- Nom de chaque langue, écrit dans sa propre langue (le choix se lit même dans une langue qu'on ne comprend pas)
Locale.NAMES = { fr = "FRANÇAIS", en = "ENGLISH" } :: { [Language]: string }

-- Traductions anglaises, une table par domaine (texte français -> texte anglais) : un écran = un fichier, pour que deux
-- tâches ne se marchent pas dessus. Ajouter un fichier : l'ajouter aussi à cette liste.
Locale.EN_TABLES = {
	require(LocaleFolder.en.Common),
	require(LocaleFolder.en.Menu),
	require(LocaleFolder.en.Settings),
	require(LocaleFolder.en.HUD),
	require(LocaleFolder.en.Shop),
	require(LocaleFolder.en.Equipment),
	require(LocaleFolder.en.Infos),
	require(LocaleFolder.en.Lobby),
	require(LocaleFolder.en.Misc),
	require(LocaleFolder.en.Chat),
	require(LocaleFolder.en.Tutorial),
} :: { { [string]: string } }

local EN: { [string]: string } = {}
for _, entries in Locale.EN_TABLES do
	for fr, en in entries do
		EN[fr] = en
	end
end

local current: Language = Locale.DEFAULT
local listeners: { (Language) -> () } = {}
-- Textes posés par apply/bind : objet -> { propriété, producteur, dernier texte écrit }. Références fortes, retirées à
-- la destruction de l'objet (Destroying) ou quand plus aucune propriété n'est suivie. Piège : pas de clés faibles, Roblox
-- recycle la référence Lua d'une Instance que plus aucune variable ne tient, l'entrée disparaîtrait avec le libellé
-- encore à l'écran (vu en jeu : la moitié des textes restait en français).
type Binding = { prop: string, produce: () -> string, last: string }
local bindings: { [Instance]: { [string]: Binding } } = {}
local destroyConnections: { [Instance]: RBXScriptConnection } = {}

-- Cette méthode permet d'oublier un objet suivi lorsqu'il est détruit ou qu'il n'a plus de texte à suivre.
local function forget(object: Instance)
	bindings[object] = nil
	local connection = destroyConnections[object]
	if connection then
		connection:Disconnect()
		destroyConnections[object] = nil
	end
end

-- Cette méthode permet de savoir si une valeur est une langue proposée lorsque des réglages sont lus ou validés.
function Locale.isLanguage(value: any): boolean
	return table.find(Locale.LANGUAGES, value) ~= nil
end

-- Cette méthode permet de choisir la langue par défaut d'un joueur d'après la langue de son compte Roblox
-- (`LocalizationService.RobloxLocaleId`, « fr-fr », « en-us »…) lorsqu'il n'en a pas choisi : français pour un compte
-- français, anglais sinon.
function Locale.fromLocaleId(localeId: any): Language
	if type(localeId) == "string" and string.lower(string.sub(localeId, 1, 2)) == "fr" then
		return "fr"
	end
	return Locale.DEFAULT
end

-- Cette méthode permet de donner la langue à afficher lorsque le réglage du joueur (nil : pas choisi) et la langue de
-- son compte sont connus.
function Locale.resolve(setting: any, localeId: any): Language
	if Locale.isLanguage(setting) then
		return setting
	end
	return Locale.fromLocaleId(localeId)
end

-- Cette méthode permet de renvoyer la langue affichée lorsqu'un module en dépend (choix des voix, réglages).
function Locale.get(): Language
	return current
end

-- Cette méthode permet d'écrire un nombre mis en forme à la française (« 1 100 », « 5,34 % ») à l'anglaise
-- (« 1,100 », « 5.34% ») lorsqu'il s'affiche en anglais ; un texte qui n'est pas qu'un nombre est rendu tel quel.
function Locale.number(language: Language, text: string): string
	if language ~= "en" or not string.find(text, "%d") or not string.match(text, "^[%d%s,%%+%-]+$") then
		return text
	end
	text = string.gsub(text, "(%d),(%d)", "%1.%2")
	local count
	repeat
		text, count = string.gsub(text, "(%d) (%d%d%d)", "%1,%2")
	until count == 0
	return (string.gsub(text, "(%d) %%", "%1%%"))
end

-- Cette méthode permet de remplacer les paramètres `{nom}` d'un texte par leurs valeurs lorsqu'il est traduit ;
-- un paramètre absent reste tel quel (repérable à l'écran), un nombre mis en forme suit la langue.
local function fill(language: Language, text: string, args: { [string]: any }?): string
	if not args then
		return text
	end
	return (
		string.gsub(text, "{([%w_]+)}", function(name)
			local value = args[name]
			if value == nil then
				return nil
			end
			return Locale.number(language, tostring(value))
		end)
	)
end

-- Cette méthode permet de traduire un texte français dans une langue donnée lorsque la langue n'est pas forcément celle
-- affichée (serveur, tests) ; un texte sans traduction est rendu tel quel.
function Locale.translate(language: Language, fr: string, args: { [string]: any }?): string
	local text = if language == "en" then EN[fr] or Locale.number(language, fr) else fr
	return fill(language, text, args)
end

-- Cette méthode permet de traduire un texte français dans la langue affichée lorsqu'un écran calcule un libellé ; un
-- texte calculé ainsi ne suit pas un changement de langue : le poser par `Locale.apply`, ou le recalculer dans
-- `Locale.onChanged`.
function Locale.t(fr: string, args: { [string]: any }?): string
	return Locale.translate(current, fr, args)
end

-- Cette méthode permet de savoir si un texte français a une traduction anglaise lorsque les tests vérifient les écrans.
function Locale.hasEnglish(fr: string): boolean
	return EN[fr] ~= nil
end

-- Cette méthode permet de renvoyer toutes les traductions anglaises lorsque les tests les vérifient.
function Locale.english(): { [string]: string }
	return EN
end

-- Cette méthode permet de poser sur un objet (propriété `Text` par défaut) un texte calculé par `produce` lorsqu'il doit
-- suivre la langue : il est recalculé à chaque changement de langue, tant que personne n'a écrit autre chose par-dessus
-- (un `label.Text = …` direct reprend la main sans être écrasé).
function Locale.bind(object: Instance, produce: () -> string, prop: string?)
	local property = prop or "Text"
	local text = produce();
	(object :: any)[property] = text
	local perObject = bindings[object]
	if not perObject then
		perObject = {}
		bindings[object] = perObject
		local ok, destroying = pcall(function()
			return (object :: any).Destroying
		end)
		if ok and destroying then
			destroyConnections[object] = destroying:Connect(function()
				forget(object)
			end)
		end
	end
	perObject[property] = { prop = property, produce = produce, last = text }
end

-- Cette méthode permet de poser un texte français traduit sur un libellé lorsqu'un écran l'affiche ; il suit ensuite
-- les changements de langue (cf. `Locale.bind`). `prop` : autre propriété texte (`PlaceholderText`).
function Locale.apply(object: Instance, fr: string, args: { [string]: any }?, prop: string?)
	Locale.bind(object, function()
		return Locale.t(fr, args)
	end, prop)
end

-- Cette méthode permet d'être prévenu d'un changement de langue lorsqu'un écran affiche des textes calculés (listes,
-- valeurs de réglages) qu'il doit recalculer ; renvoie de quoi se désabonner.
function Locale.onChanged(callback: (Language) -> ()): () -> ()
	table.insert(listeners, callback)
	return function()
		local index = table.find(listeners, callback)
		if index then
			table.remove(listeners, index)
		end
	end
end

-- Cette méthode permet de changer la langue affichée lorsque le joueur la choisit ou que ses réglages arrivent : les
-- textes posés par apply/bind sont réécrits, puis les abonnés prévenus. Sans effet si la langue ne change pas.
function Locale.setLanguage(language: Language)
	if not Locale.isLanguage(language) or language == current then
		return
	end
	current = language
	for object, perObject in bindings do
		for property, binding in perObject do
			local ok, value = pcall(function()
				return (object :: any)[property]
			end)
			if not ok or value ~= binding.last then
				perObject[property] = nil -- réécrit par l'écran entre-temps : il n'est plus traduit d'ici
				continue
			end
			local produced, text = pcall(binding.produce)
			if produced then
				(object :: any)[property] = text
				binding.last = text
			else
				warn("[Locale] texte non recalculé :", text)
			end
		end
		if next(perObject) == nil then
			forget(object)
		end
	end
	for _, callback in table.clone(listeners) do
		task.spawn(callback, language)
	end
end

return Locale
