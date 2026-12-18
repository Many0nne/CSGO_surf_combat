-- Règles pures des composants de la charte (#772, docs/ui/refonte/SPEC.md sections 3, 5 et 6) : état d'un composant,
-- couleurs et transparences par état, losanges de rareté, zone cliquable, échelle des menus, curseur, pastille.
-- Sans Instance (module requis : UITheme). Testées sous Lune (tests/specs/UIKitRules.spec.luau).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))

local C = UITheme.Colors
local S = UITheme.Surface

local UIKitRules = {}

export type State = "rest" | "hover" | "press" | "disabled"

-- Aspect d'un composant dans un état : fond, texte et échelle (appui 0,97)
export type Visual = {
	background: Color3,
	backgroundTransparency: number,
	text: Color3,
	textTransparency: number,
	scale: number,
}

-- Échelle d'un composant appuyé
UIKitRules.PRESS_SCALE = 0.97
-- Côté minimal d'une zone cliquable (px de maquette) : un visuel plus petit reçoit une zone invisible agrandie
UIKitRules.HIT_MIN = 44
-- Échelle des menus refaits : min(hauteur / 720, largeur / 1280), bornée ; sous le minimum, la zone principale défile
UIKitRules.MENU_SCALE_MIN = 0.6
UIKitRules.MENU_SCALE_MAX = 1.6
-- Petits rendus d'arme (cartes, emplacements de l'Inventaire) : marge au-dessus et au-dessous de l'arme cadrée à la
-- hauteur, et part de la demi-largeur laissée entre la crosse et le bord gauche quand l'arme dépasse du cadre
UIKitRules.SMALL_ART_MARGIN = 1.04
UIKitRules.SMALL_ART_EDGE = 0.03
-- Une arme plus longue que ce multiple du rapport du cadre est coupée plutôt que réduite (AWP oui, M9 non)
UIKitRules.SMALL_ART_CROP = 1.3
-- Durée d'affichage du motif d'un refus sur une touche (s)
UIKitRules.KEY_REFUSAL_TIME = 1.5
-- Nombre de losanges par rareté : il double la couleur pour les daltoniens ; d'origine ou rareté inconnue : aucun
UIKitRules.DIAMONDS = { legendary = 4, exceptional = 3, rare = 2, common = 1 } :: { [string]: number }

-- Cette méthode permet de déduire l'état affiché d'un composant lorsque souris, appui ou disponibilité changent :
-- indisponible prime, puis appui, puis survol.
function UIKitRules.state(enabled: boolean, pressed: boolean, hovered: boolean): State
	if not enabled then
		return "disabled"
	elseif pressed then
		return "press"
	elseif hovered then
		return "hover"
	end
	return "rest"
end

-- Cette méthode permet de donner l'échelle d'un composant lorsque son état change (0,97 à l'appui, sinon 1).
function UIKitRules.scale(state: State): number
	return if state == "press" then UIKitRules.PRESS_SCALE else 1
end

-- Cette méthode permet de composer un aspect lorsqu'une règle de composant le renvoie.
local function visual(background: Color3, bgAlpha: number, text: Color3, textAlpha: number, state: State): Visual
	return {
		background = background,
		backgroundTransparency = bgAlpha,
		text = text,
		textTransparency = textAlpha,
		scale = UIKitRules.scale(state),
	}
end

-- Cette méthode permet d'obtenir l'aspect d'un bouton de 220 x 56 lorsque son état change : principal en ambre (texte
-- Ground), secondaire en os translucide ; indisponible, les deux deviennent os à 0,92 et texte os à 0,55.
function UIKitRules.buttonVisual(kind: "primary" | "secondary", state: State): Visual
	if state == "disabled" then
		return visual(C.Bone, S.Disabled, C.Bone, S.DisabledText, state)
	elseif kind == "primary" then
		local color = if state == "press" then C.AccentPress elseif state == "hover" then C.AccentHover else C.Accent
		return visual(color, 0, C.Ground, 0, state)
	end
	local alpha = if state == "press"
		then S.SecondaryPress
		elseif state == "hover" then S.SecondaryHover
		else S.Secondary
	return visual(C.Bone, alpha, C.Bone, 0, state)
end

-- Cette méthode permet d'appliquer une opacité de groupe à une transparence lorsqu'un ensemble s'estompe sans
-- CanvasGroup (choix indisponible à 0,6) : 1 - opacité x (1 - transparence).
function UIKitRules.withOpacity(transparency: number, opacity: number): number
	return 1 - opacity * (1 - transparency)
end

-- Cette méthode permet d'obtenir l'aspect d'un choix (emplacement, catégorie, caisse) lorsque son état change : voile à
-- 0,40, 0,20 au survol ; actif = aplat os, texte Ground ; indisponible = tout à 0,6 d'opacité.
function UIKitRules.choiceVisual(state: State, active: boolean): Visual
	if state == "disabled" then
		local opacity = S.DisabledChoice
		return visual(
			C.Veil,
			UIKitRules.withOpacity(S.Panel, opacity),
			C.Bone,
			UIKitRules.withOpacity(0, opacity),
			state
		)
	elseif active then
		return visual(C.Bone, 0, C.Ground, 0, state)
	end
	local base = if state == "rest" then S.Panel else S.PanelHover
	return visual(C.Veil, base, C.Bone, 0, state)
end

-- Cette méthode permet d'obtenir l'aspect d'une option d'un réglage à choix lorsqu'elle change : os à 0,90 au repos,
-- aplat os à texte Ground quand elle est choisie. La spec ne donne pas de survol : seul l'appui (0,97) réagit.
function UIKitRules.optionVisual(state: State, active: boolean): Visual
	if active then
		return visual(C.Bone, 0, C.Ground, 0, state)
	end
	return visual(C.Bone, S.Option, C.Bone, 0, state)
end

-- Cette méthode permet de donner la couleur du texte d'un onglet ou d'un filtre lorsque son état change : TextSoft au
-- repos, os au survol, à l'appui et quand il est actif (le trait os de 3 px marque l'actif).
function UIKitRules.tabColor(state: State, active: boolean): Color3
	return if active or state == "hover" or state == "press" then C.Bone else C.TextSoft
end

-- Cette méthode permet de donner la transparence de l'anneau intérieur (3 px, os) d'une carte de skin lorsque son état
-- change : opaque sur la carte regardée, 0,55 au survol ou à l'appui, absent (1) sinon.
function UIKitRules.cardRing(state: State, watched: boolean): number
	if watched then
		return 0
	elseif state == "hover" or state == "press" then
		return S.HoverRing
	end
	return 1
end

-- Cette méthode permet de donner le nombre de losanges d'une rareté lorsqu'une carte ou une ligne la montre ; skin
-- d'origine (nil) ou rareté inconnue : aucun.
function UIKitRules.diamondCount(rarity: string?): number
	return if rarity then UIKitRules.DIAMONDS[rarity] or 0 else 0
end

-- Cette méthode permet de donner le fond d'une carte de skin lorsqu'elle est construite : couleur de sa rareté, gris
-- d'origine sans rareté.
function UIKitRules.cardBackground(rarity: string?): Color3
	local entry = if rarity then (UITheme.Rarity :: any)[rarity] else nil
	return if entry then entry.Card else C.CardOrigin
end

-- Cette méthode permet de donner la couleur des losanges d'une rareté lorsqu'ils sont dessinés (nil : aucun losange).
function UIKitRules.diamondColor(rarity: string?): Color3?
	local entry = if rarity then (UITheme.Rarity :: any)[rarity] else nil
	return if entry then entry.Diamond else nil
end

-- Cette méthode permet de donner la taille d'une zone cliquable lorsqu'un visuel est plus petit que 44 px : chaque côté
-- est porté à 44 au moins, le visuel reste centré dedans.
function UIKitRules.hitSize(width: number, height: number): (number, number)
	return math.max(width, UIKitRules.HIT_MIN), math.max(height, UIKitRules.HIT_MIN)
end

-- Cette méthode permet de calculer l'échelle brute d'un menu refait lorsque la fenêtre change : le bloc de 1280 x 720
-- tient dans l'écran (min des deux rapports), avant bornage.
function UIKitRules.rawMenuScale(width: number, height: number): number
	local layout = UITheme.Layout
	return math.min(height / layout.ReferenceHeight, width / layout.ReferenceWidth)
end

-- Cette méthode permet de calculer l'échelle d'un menu refait lorsque la fenêtre change : min(h / 720, w / 1280),
-- bornée entre 0,6 et 1,6.
function UIKitRules.menuScale(width: number, height: number): number
	return math.clamp(UIKitRules.rawMenuScale(width, height), UIKitRules.MENU_SCALE_MIN, UIKitRules.MENU_SCALE_MAX)
end

-- Cette méthode permet de savoir si la zone principale d'un menu doit défiler verticalement lorsque la fenêtre est trop
-- petite : échelle brute sous le minimum (la barre du haut reste fixe).
function UIKitRules.menuScrolls(width: number, height: number): boolean
	return UIKitRules.rawMenuScale(width, height) < UIKitRules.MENU_SCALE_MIN
end

-- Placement du bloc d'un menu refait dans la fenêtre (px écran) : échelle, coin haut gauche, hauteur à faire défiler
export type MenuLayout = { scale: number, x: number, y: number, canvasHeight: number, scrolls: boolean }

-- Haut du contenu des pages (px de maquette : grand rendu, colonne de gauche) et écart minimal sous les boutons Roblox
UIKitRules.MENU_CONTENT_TOP = 84
UIKitRules.MENU_TOPBAR_GAP = 8

-- Cette méthode permet de placer le bloc de 1280 x 720 d'un menu refait lorsque la fenêtre ou la barre de Roblox
-- change : centré à l'échelle menuScale, descendu si son contenu (y = 84) passerait sous les boutons Roblox
-- (`topInset`, px écran), jamais au-dessus du bord ; s'il dépasse alors la fenêtre, la page défile verticalement.
function UIKitRules.menuLayout(width: number, height: number, topInset: number): MenuLayout
	local layout = UITheme.Layout
	local scale = UIKitRules.menuScale(width, height)
	local blockWidth, blockHeight = layout.ReferenceWidth * scale, layout.ReferenceHeight * scale
	local centered = (height - blockHeight) / 2
	local belowTopbar = topInset + UIKitRules.MENU_TOPBAR_GAP - UIKitRules.MENU_CONTENT_TOP * scale
	local y = math.floor(math.max(0, centered, belowTopbar) + 0.5)
	local canvasHeight = math.max(height, math.ceil(y + blockHeight))
	return {
		scale = scale,
		x = math.floor((width - blockWidth) / 2 + 0.5),
		y = y,
		canvasHeight = canvasHeight,
		scrolls = canvasHeight > height,
	}
end

-- Barre du haut des menus refaits (SPEC section 6) : onglets à partir de x = 268 du bloc, à y = 10, 60 px de haut
UIKitRules.TOP_BAR_X = 268
UIKitRules.TOP_BAR_Y = 10
UIKitRules.TOP_BAR_HEIGHT = 60
UIKitRules.TOP_BAR_GAP = 8 -- écart minimal (px écran) entre les boutons Roblox et le premier onglet

-- Cette méthode permet de placer la barre du haut d'un menu refait (px écran) lorsque la fenêtre ou la barre de Roblox
-- change : à x = 268 du bloc, mais jamais sur les boutons Roblox (`insetLeft` : bord gauche de la zone libre de
-- `GuiService.TopbarInset`), à y = 10 du bloc ; fixe quand le bloc défile (le haut du bloc défilant n'y entre pas).
function UIKitRules.topBarPosition(layout: MenuLayout, insetLeft: number): (number, number)
	local x = math.max(layout.x + UIKitRules.TOP_BAR_X * layout.scale, insetLeft + UIKitRules.TOP_BAR_GAP)
	local y = layout.y + UIKitRules.TOP_BAR_Y * layout.scale
	return math.floor(x + 0.5), math.floor(y + 0.5)
end

-- Marge de chaque côté d'un onglet de la barre du haut (px de maquette) : 13 voulus (SPEC section 6), resserrée jusqu'à
-- ce plancher quand la barre déborderait sur le solde (téléphone : onglets poussés à droite par les boutons Roblox,
-- décision de l'utilisateur, #772 étape 7) ; écart gardé entre le dernier onglet et le solde
UIKitRules.TAB_PADDING = 13
UIKitRules.TAB_PADDING_MIN = 4
UIKitRules.TAB_BALANCE_GAP = 16

-- Cette méthode permet de donner la marge de chaque côté des onglets de la barre du haut lorsque la fenêtre, le solde ou
-- la langue changent : la marge voulue (13) si la barre tient dans `available` (px de maquette entre son début et le
-- solde, écart compris), sinon la plus grande qui tient, jamais sous TAB_PADDING_MIN. `textWidth` : largeur des
-- onglets sans leurs marges ; `count` : nombre d'onglets. Rien n'est masqué ni passé à la ligne.
function UIKitRules.tabPadding(available: number, textWidth: number, count: number): number
	if count <= 0 then
		return UIKitRules.TAB_PADDING
	end
	local fit = math.floor((available - UIKitRules.TAB_BALANCE_GAP - textWidth) / (2 * count))
	return math.clamp(fit, UIKitRules.TAB_PADDING_MIN, UIKitRules.TAB_PADDING)
end

-- Cette méthode permet de savoir si un petit rendu d'arme (`length` x `height` de profil) doit être cadré à la hauteur et
-- coupé lorsqu'il est posé dans un cadre de rapport `aspect` : arme bien plus allongée que le cadre (AWP).
function UIKitRules.smallArtCrops(length: number, height: number, aspect: number): boolean
	return height > 0 and length / height > aspect * UIKitRules.SMALL_ART_CROP
end

-- Cette méthode permet de donner le texte d'une pastille lorsque son nombre change ; nil à zéro ou moins (elle
-- disparaît).
function UIKitRules.badgeText(count: number): string?
	if count <= 0 then
		return nil
	end
	return tostring(math.floor(count))
end

-- Cette méthode permet de placer la poignée d'un curseur lorsque sa valeur change : part de la piste remplie, de 0 à 1.
function UIKitRules.sliderFraction(value: number, minValue: number, maxValue: number): number
	if maxValue <= minValue then
		return 0
	end
	return math.clamp((value - minValue) / (maxValue - minValue), 0, 1)
end

-- Cette méthode permet de convertir une position sur la piste d'un curseur en valeur lorsqu'il est cliqué ou glissé :
-- `fraction` est bornée à [0, 1], la valeur arrondie au pas `step` s'il est donné, puis bornée.
function UIKitRules.sliderValue(fraction: number, minValue: number, maxValue: number, step: number?): number
	local value = minValue + (maxValue - minValue) * math.clamp(fraction, 0, 1)
	if step and step > 0 then
		value = minValue + math.round((value - minValue) / step) * step
	end
	return math.clamp(value, minValue, maxValue)
end

return UIKitRules
