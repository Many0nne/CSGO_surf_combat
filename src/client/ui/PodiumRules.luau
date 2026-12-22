-- Règles pures de la charte « Podium » (docs/ui.md) : échelle globale des menus, conversion des tailles de texte de la
-- maquette (px CSS à 1080p) en TextSize Roblox, géométrie des éléments inclinés. Testées dans PodiumRules.spec.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))

local P = UITheme.Podium

local PodiumRules = {}

export type TextKind = "display" | "body"

local TAN = math.tan(math.rad(P.Skew))
local COS = math.cos(math.rad(P.Skew))

-- Cette méthode permet de donner l'échelle globale d'un menu Podium (1 à 1920 x 1080) lorsque la taille de l'écran
-- change : fixée par le côté le plus contraint, comme le LISEZMOI section 0.
function PodiumRules.scale(width: number, height: number): number
	if width <= 0 or height <= 0 then
		return 1
	end
	return math.min(width / P.Width, height / P.Height)
end

-- Cette méthode permet de donner la taille CSS réellement utilisée pour un texte lorsque l'écran est petit : au-dessus
-- de FloorScale rien ne change, en dessous un texte ne descend plus sous MinText x FloorScale px à l'écran.
function PodiumRules.flooredCss(css: number, scale: number): number
	if scale >= P.FloorScale or scale <= 0 then
		return css
	end
	return math.max(css, P.MinText * P.FloorScale / scale)
end

-- Cette méthode permet de convertir une taille de la maquette (px CSS) en TextSize Roblox lorsqu'un texte Podium est
-- posé ; renvoie aussi le facteur d'agrandissement à confier à une UIScale quand le TextSize dépasserait le plafond.
function PodiumRules.textSize(css: number, kind: TextKind, scale: number?): (number, number)
	local factor = P.CssFactor[kind] or 1
	local size = PodiumRules.flooredCss(css, scale or 1) * factor
	if size <= P.MaxTextSize then
		return math.floor(size + 0.5), 1
	end
	return P.MaxTextSize, size / P.MaxTextSize
end

-- Cette méthode permet de donner la hauteur de ligne (TextSize à l'échelle 1) d'un texte de la maquette lorsqu'un cadre
-- de texte est dimensionné.
function PodiumRules.lineHeight(css: number, kind: TextKind): number
	local size, grow = PodiumRules.textSize(css, kind, 1)
	return size * grow
end

-- Cette méthode permet de donner le décalage horizontal d'un élément incliné de hauteur `height` (haut décalé vers la
-- droite de height x tan 12°, ou de l'angle `angle` en degrés) lorsque sa forme ou son cadre de découpe est calculé.
function PodiumRules.skewShift(height: number, angle: number?): number
	return height * (if angle then math.tan(math.rad(angle)) else TAN)
end

-- Cette méthode permet de donner la largeur du rectangle tourné de 12° qui, découpé en haut et en bas, dessine un
-- parallélogramme de largeur horizontale `width` lorsqu'un élément incliné est construit.
function PodiumRules.rotatedWidth(width: number): number
	return width * COS
end

-- Cette méthode permet de donner la hauteur du rectangle tourné qui couvre toute la hauteur `height` du cadre de
-- découpe, sur une largeur `width`, lorsqu'un élément incliné (de 12°, ou de `angle` degrés) est construit (marge
-- comprise).
function PodiumRules.rotatedHeight(width: number, height: number, angle: number?): number
	local rad = math.rad(angle or P.Skew)
	return (height + width * math.sin(rad)) / math.cos(rad) + 2 * height + 8
end

-- Cette méthode permet de placer le centre du rectangle tourné dont le bord gauche passe par le point (x, y) du bas du
-- grand bloc, lorsque le bloc ou son filet jaune est posé ; `width` est la largeur du rectangle (non tourné), `angle`
-- son inclinaison en degrés (12° par défaut ; 8° pour la colonne du menu en partie).
function PodiumRules.slabCenter(x: number, y: number, width: number, angle: number?): (number, number)
	local half = width / 2
	local rad = math.rad(angle or P.Skew)
	return x + half * math.cos(rad), y + half * math.sin(rad)
end

-- Cette méthode permet de placer le groupe d'onglets de la barre lorsque sa largeur, celle du solde ou de l'écran change
-- (px de maquette) : centré sur l'écran (choix de l'utilisateur, la maquette le pose à x 402), décalé du minimum
-- nécessaire pour laisser libre la zone des boutons Roblox (`minLeft`), puis pour ne pas toucher le solde (`rightLimit` :
-- bord gauche du solde moins l'écart voulu). La zone Roblox prime si les deux ne tiennent pas.
function PodiumRules.navLeft(barWidth: number, navWidth: number, minLeft: number, rightLimit: number): number
	local left = (barWidth - navWidth) / 2
	left = math.min(left, rightLimit - navWidth)
	return math.max(left, minLeft)
end

-- Remontée minimale du facteur de la barre : en dessous, la différence vient de l'arrondi des largeurs mesurées
local FIT_HYSTERESIS = 0.04
-- Marge du seul rétrécissement : arrondi au px réel des largeurs à petite échelle. Pas sur le choix du titre, qui
-- disparaîtrait alors qu'il tient (1920 x 1080 au shop : 1 px de marge)
local FIT_SLACK = 14

-- Cette méthode permet de choisir le resserrement de la barre lorsque sa largeur ou celle de son contenu change (px de
-- maquette) : niveau complet, puis niveau réduit à son bloc, puis facteur de réduction de toute la barre. Renvoie
-- « réduit » et le facteur. Les largeurs reçues sont ramenées au facteur 1 ; mesurées sous une UIScale, elles bougent de
-- quelques px avec le facteur `current` : il baisse librement mais ne remonte que de FIT_HYSTERESIS au moins, sinon la
-- barre oscille.
function PodiumRules.barFit(
	available: number,
	fixed: number,
	fullLevel: number,
	compactLevel: number,
	current: number?
): (boolean, number)
	-- Cette méthode permet de garder le facteur appliqué lorsque le facteur voulu ne le dépasse que de peu.
	local function settle(wanted: number): number
		if current and wanted > current and wanted - current < FIT_HYSTERESIS then
			return current
		end
		return wanted
	end
	if fixed + fullLevel <= available then
		return false, settle(1)
	end
	local need = fixed + compactLevel
	local compact = compactLevel < fullLevel
	if need <= available or need <= 0 then
		return compact, settle(1)
	end
	return compact, settle(math.max(math.floor((available - FIT_SLACK) / need * 100) / 100, 0.1))
end

-- Mot géant du bloc : posé à 90 px du bord du bloc et 45 px sous son haut dans la maquette (D-Podium.html)
PodiumRules.OUTLINE_INSET = 90
PodiumRules.OUTLINE_TOP = 45

-- Cette méthode permet de donner l'abscisse (px de maquette) du mot géant droit lorsque le grand bloc est construit : en
-- CSS il est contre-incliné dans le bloc incliné depuis son pied, ce qui le décale d'un bloc constant vers la droite
-- (tan 12° x écart entre le pied du bloc et le centre des trois lignes).
function PodiumRules.outlineLeft(): number
	local slabHeight = P.Height - P.HeaderHeight
	local blockCenter = PodiumRules.OUTLINE_TOP + 1.5 * P.OutlineSize * P.OutlineLineHeight
	return P.SlabLeft + PodiumRules.OUTLINE_INSET + PodiumRules.skewShift(slabHeight - blockCenter)
end

-- Cette méthode permet de donner la couleur opaque d'un panneau d'encre posé sur le grand bloc lorsqu'une page Podium
-- le construit : l'encre à `opacity` (0,92 dans la maquette) mélangée à la couleur du bloc, sans transparence (le mot
-- géant ne se voit pas au travers).
function PodiumRules.panelColor(slab: Color3, ink: Color3, opacity: number): Color3
	return slab:Lerp(ink, math.clamp(opacity, 0, 1))
end

-- Cette méthode permet de donner la hauteur des lignes d'une liste lorsqu'elle doit tenir dans `available` px sans
-- défilement : `maxHeight` (cote de la maquette) tant que tout tient, sinon réduite, jamais sous `minHeight`.
function PodiumRules.fitRows(count: number, available: number, maxHeight: number, minHeight: number): number
	if count <= 0 then
		return maxHeight
	end
	return math.clamp(math.floor(available / count), minHeight, maxHeight)
end

-- Cette méthode permet de donner la clé de rareté Podium (`origin` sans rareté) lorsqu'un skin est affiché : id de
-- ShopCatalog.RARITIES, connu de UITheme.Podium.Rarity, sinon d'origine.
function PodiumRules.rarityKey(rarity: { id: string }?): string
	if rarity and P.Rarity[rarity.id] then
		return rarity.id
	end
	return "origin"
end

return PodiumRules
