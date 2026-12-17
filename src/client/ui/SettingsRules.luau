-- Règles pures de l'écran Réglages refait (#772, étape 4 ; sources/Reglages.dc.html) : catégories, options des réglages
-- à choix (segments côte à côte), ligne unique de la molette, RETOUR selon la présentation, largeurs des lignes et des
-- curseurs, motifs de refus d'une touche. Sans Instance ni service. Testées sous Lune (tests/specs/SettingsRules.spec.luau).
-- Les libellés sont des textes français, traduits à l'affichage (Locale).
local SettingsRules = {}

export type Option = { label: string, value: any }
export type Mode = "page" | "modal"

-- Catégories de la colonne de gauche, dans l'ordre d'avant la refonte, en casse de phrase (titre en capitales)
SettingsRules.CATEGORIES = {
	"Général",
	"Souris",
	"Manette",
	"Mouvement",
	"Son",
	"Touches",
	"Graphismes",
	"Viseur",
}
-- Catégorie qui laisse à droite la place de l'aperçu du viseur
SettingsRules.CROSSHAIR_CATEGORY = 8

-- Cotes en px de maquette : une ligne de 54 px plus son filet de 1 px (bordure CSS hors de la hauteur : pas de 55 px
-- mesuré sur Reg-Viseur.png et Reg-Son.png) ; lignes sur 912 px (732 dans Viseur, aperçu à droite) ; piste du curseur
-- de 420 px (300 dans Viseur), puis 24 px et la valeur sur 56 px
SettingsRules.ROW_HEIGHT = 55
SettingsRules.ROW_WIDTH = 912
SettingsRules.ROW_WIDTH_NARROW = 732
SettingsRules.TRACK_WIDTH = 420
SettingsRules.TRACK_WIDTH_NARROW = 300
SettingsRules.SLIDER_GAP = 24
SettingsRules.SLIDER_VALUE = 56

-- Ligne unique de la molette (« Arme suivante à la molette ») : le geste qui passe à l'arme suivante. Mêmes valeurs
-- que le réglage `wheel` (PlayerSettings.WHEEL_MODES) : « previous » = molette vers le bas, comme avant la refonte
SettingsRules.WHEEL_OPTIONS = {
	{ label = "Vers le bas", value = "previous" },
	{ label = "Vers le haut", value = "next" },
	{ label = "Aucune", value = "off" },
} :: { Option }

-- Affichage des touches (#197), valeurs de PlayerSettings
SettingsRules.KEY_DISPLAY_OPTIONS = {
	{ label = "Désactivé", value = "off" },
	{ label = "Simple", value = "simple" },
	{ label = "Complet", value = "full" },
} :: { Option }

-- Nom de chaque langue, écrit dans sa propre langue et jamais traduit (le choix se lit même dans une langue qu'on ne
-- comprend pas)
SettingsRules.LANGUAGE_NAMES = { fr = "Français", en = "English" } :: { [string]: string }

-- Motif d'un refus de touche (PlayerSettings.assignKey / assignHudKey), affiché 1,5 s dans la boîte ; toute autre
-- raison : « Touche non proposée »
SettingsRules.KEY_REFUSALS = {
	reserved = "Réservée au jeu",
	hud = "Prise par le HUD",
	slot = "Prise par une arme",
} :: { [string]: string }
SettingsRules.KEY_REFUSAL_DEFAULT = "Touche non proposée"

-- Cette méthode permet de composer un réglage oui / non (première option = vrai) lorsqu'une ligne à deux segments est
-- construite.
function SettingsRules.toggle(onLabel: string, offLabel: string): { Option }
	return { { label = onLabel, value = true }, { label = offLabel, value = false } }
end

-- Cette méthode permet de savoir si l'écran montre RETOUR lorsqu'il s'ouvre : seulement ouvert en partie (« modal »,
-- menu en partie) ; au menu, la barre du haut suffit (SPEC section 1).
function SettingsRules.showsBack(mode: Mode): boolean
	return mode == "modal"
end

-- Cette méthode permet de donner la largeur des lignes d'une catégorie lorsqu'elle est construite (Viseur plus étroit).
function SettingsRules.rowWidth(category: number): number
	return if category == SettingsRules.CROSSHAIR_CATEGORY
		then SettingsRules.ROW_WIDTH_NARROW
		else SettingsRules.ROW_WIDTH
end

-- Cette méthode permet de donner la largeur totale d'un curseur (piste, écart, valeur) lorsqu'une ligne en pose un.
function SettingsRules.sliderWidth(category: number): number
	local track = if category == SettingsRules.CROSSHAIR_CATEGORY
		then SettingsRules.TRACK_WIDTH_NARROW
		else SettingsRules.TRACK_WIDTH
	return track + SettingsRules.SLIDER_GAP + SettingsRules.SLIDER_VALUE
end

-- Cette méthode permet de placer la n-ième ligne visible (0 en tête) d'une catégorie lorsqu'elle est posée ou que des
-- lignes apparaissent (touches des armes équipées).
function SettingsRules.rowY(index: number): number
	return index * SettingsRules.ROW_HEIGHT
end

-- Cette méthode permet de trouver la valeur affichée d'un réglage à choix lorsque les réglages changent : la valeur
-- reçue si elle est une option, sinon nil (la ligne garde son choix).
function SettingsRules.optionValue(options: { Option }, value: any): any
	for _, option in options do
		if option.value == value then
			return value
		end
	end
	return nil
end

-- Cette méthode permet d'écrire le nom d'une arme équipée dans une ligne de Touches (« Arme 1 · AWP ») lorsque
-- l'équipement change : nom de l'outil, mots séparés (« M9Bayonet » → « M9 Bayonet »), sans capitales forcées.
function SettingsRules.weaponName(toolName: string): string
	return (string.gsub(toolName, "([%l%d])(%u)", "%1 %2"))
end

-- Cette méthode permet de donner le motif affiché d'un refus de touche lorsque le joueur choisit une touche refusée.
function SettingsRules.refusalText(reason: string?): string
	return reason and SettingsRules.KEY_REFUSALS[reason] or SettingsRules.KEY_REFUSAL_DEFAULT
end

return SettingsRules
