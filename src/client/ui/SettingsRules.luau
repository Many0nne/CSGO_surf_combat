-- Règles pures de l'écran Réglages (docs/ui.md « Réglages (charte Podium) ») : ordre des catégories de la maquette
-- H-Reglages, compte d'options, ton d'une valeur de choix, aide du panneau, position d'un curseur. Testées dans
-- SettingsRules.spec. Décrit aussi l'habillage (`Skin`) que SettingsMenu demande à ses deux présentations : la page
-- Podium du menu principal (SettingsPodium) et la surcouche du menu en partie (SettingsModal).
local SettingsRules = {}

-- Ordre des catégories de la maquette (colonne de gauche) ; une catégorie absente de la liste vient après, dans
-- l'ordre de construction
SettingsRules.PODIUM_ORDER = {
	"GÉNÉRAL",
	"GRAPHISMES",
	"MOUVEMENT",
	"SOURIS",
	"MANETTE",
	"SON",
	"TOUCHES",
	"VISEUR",
	"LUNETTE", -- absente de la maquette : réglages de la lunette des armes à scope, après le viseur
}

-- Aides en haut à droite du panneau, selon les lignes de la catégorie
SettingsRules.HINT_CHOICE = "CLIC SUR ‹ › POUR CHANGER"
SettingsRules.HINT_KEYS = "CLIC SUR UNE TOUCHE POUR CHANGER"

-- Option d'un choix fermé : libellé (français), valeur enregistrée, couleur propre (viseur) ou icône (modale)
export type PickerOption = { label: string, value: any, color: Color3?, icon: string? }

-- Pièces d'un curseur posées par l'habillage : zone cliquable, repère de la souris (bord gauche = minimum), valeur
-- éditable, et dessin de la position (0 à 1)
export type SliderParts = {
	hit: GuiButton,
	track: GuiObject,
	valueBox: TextBox,
	paint: (fraction: number) -> (),
}

-- Pièces d'une touche réglable : texte affiché, état « en saisie », message de refus (vide pour l'effacer)
export type KeyParts = {
	setText: (text: string) -> (),
	setSelected: (selected: boolean) -> (),
	setHint: (text: string) -> (),
}

-- Conteneur des lignes d'une catégorie : cadre (montré seulement avec sa catégorie), largeur des lignes, haut de la
-- première ligne
export type CategoryFrame = { frame: Frame, width: number, top: number }

-- Habillage d'une présentation des Réglages : SettingsMenu y pose la logique des réglages (valeurs, enregistrement,
-- saisie des touches), l'habillage ne fait que dessiner
export type Skin = {
	name: string,
	-- Racine mise à l'échelle (attribut `Scale`) : l'aperçu du viseur l'annule pour garder ses px réels
	root: Frame,
	category: (title: string, preview: boolean) -> CategoryFrame,
	rowY: (category: CategoryFrame, index: number) -> number,
	row: (category: CategoryFrame, index: number, name: string) -> (Frame, TextLabel),
	slider: (row: Frame, label: TextLabel) -> SliderParts,
	picker: (
		row: Frame,
		options: { PickerOption },
		width: number?,
		keycap: boolean,
		onStep: (step: number) -> ()
	) -> (index: number) -> (),
	key: (row: Frame, text: string, onClick: () -> ()) -> KeyParts,
	preview: (category: CategoryFrame) -> { Frame },
	tabs: (titles: { string }, onSelect: (index: number) -> ()) -> (index: number, hint: string?) -> (),
	setCount: (index: number, count: number) -> (),
	actions: (onReset: () -> (), onBack: () -> ()) -> (),
	show: () -> (),
	hide: () -> (),
}

-- Cette méthode permet de donner l'ordre d'affichage des catégories (indices de construction) lorsque la colonne de la
-- page Podium est posée : ordre de la maquette, puis les catégories qu'elle ne connaît pas.
function SettingsRules.order(titles: { string }): { number }
	local ordered = {}
	local placed = {}
	for _, wanted in SettingsRules.PODIUM_ORDER do
		local index = table.find(titles, wanted)
		if index and not placed[index] then
			table.insert(ordered, index)
			placed[index] = true
		end
	end
	for index in ipairs(titles) do
		if not placed[index] then
			table.insert(ordered, index)
		end
	end
	return ordered
end

-- Cette méthode permet d'écrire le compte de réglages d'une catégorie (« 1 option », « 3 options ») lorsque la colonne
-- est posée ou qu'une ligne apparaît : gabarit français et ses paramètres (Locale).
function SettingsRules.countText(count: number): (string, { [string]: any })
	return if count == 1 then "{n} option" else "{n} options", { n = count }
end

-- Cette méthode permet de savoir si une valeur de choix est un état « coupé » (false, « off ») lorsqu'elle est affichée :
-- écrite en gris secondaire au lieu du blanc.
function SettingsRules.isOffValue(value: any): boolean
	return value == false or value == "off"
end

-- Cette méthode permet de choisir l'aide en haut du panneau lorsqu'une catégorie est affichée : touches à cliquer,
-- choix ‹ ›, ou rien (curseurs seuls).
function SettingsRules.hint(hasKeys: boolean, hasChoices: boolean): string?
	if hasKeys then
		return SettingsRules.HINT_KEYS
	elseif hasChoices then
		return SettingsRules.HINT_CHOICE
	end
	return nil
end

-- Cette méthode permet de placer la poignée d'un curseur (0 au minimum, 1 au maximum) lorsque sa valeur change ; une
-- plage vide donne 0.
function SettingsRules.fraction(value: number, minValue: number, maxValue: number): number
	if maxValue <= minValue then
		return 0
	end
	return math.clamp((value - minValue) / (maxValue - minValue), 0, 1)
end

return SettingsRules
