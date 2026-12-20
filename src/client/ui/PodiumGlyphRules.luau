-- Règles pures de la police bitmap des gros titres Podium (#803, docs/ui.md « Échelle ») : place de chaque lettre
-- d'un texte (avance et crénage d'Oswald 700 relevés par tools/ui/make_glyph_sheet.py), troncature, alignement dans
-- la boîte du texte. Aucune instance : `UIKit.podiumTitle` pose les ImageLabels. Testées dans PodiumGlyphRules.spec.
local PodiumGlyphRules = {}

export type Glyph = {
	sheet: number?,
	x: number?,
	y: number?,
	w: number?,
	h: number?,
	left: number?,
	top: number?,
	advance: number,
}

export type Font = {
	em: number,
	page: number,
	emPerSize: number,
	ascender: number,
	descender: number,
	sheets: { string },
	glyphs: { [string]: Glyph },
	kerning: { [string]: number },
}

-- Une lettre posée : rectangle dans sa planche (px de planche), place et taille dans le repère du texte (même unité
-- que le TextSize, origine en haut à gauche de la ligne).
export type Placed = {
	char: string,
	sheet: number,
	rectX: number,
	rectY: number,
	rectW: number,
	rectH: number,
	x: number,
	y: number,
	w: number,
	h: number,
}

export type Layout = {
	items: { Placed },
	width: number, -- somme des avances (comme TextBounds.X)
	height: number, -- hauteur de ligne (le TextSize)
	text: string, -- texte réellement posé (tronqué ou non)
}

PodiumGlyphRules.ELLIPSIS = "…"

-- Cette méthode permet de découper un texte en caractères UTF-8 lorsqu'il est mis en page ; nil si le texte n'est
-- pas de l'UTF-8 valide.
local function chars(text: string): { string }?
	if utf8.len(text) == nil then
		return nil
	end
	local list = {}
	for _, code in utf8.codes(text) do
		table.insert(list, utf8.char(code))
	end
	return list
end

-- Cette méthode permet de dire si toutes les lettres d'un texte sont dans la planche lorsqu'un titre choisit entre
-- l'image et le texte natif (une lettre absente : repli sur le texte, sans erreur).
function PodiumGlyphRules.covers(text: string, font: Font): boolean
	local list = chars(text)
	if not list then
		return false
	end
	for _, char in list do
		if not font.glyphs[char] then
			return false
		end
	end
	return true
end

-- Cette méthode permet de donner la taille d'un em (même unité que le TextSize) lorsqu'un texte est posé : relevée
-- dans Studio (emPerSize, avances de GetTextBoundsAsync), pas déduite des cotes de la police.
function PodiumGlyphRules.emSize(textSize: number, font: Font): number
	return textSize * font.emPerSize
end

-- Cette méthode permet de donner la hauteur de la ligne de base sous le haut de la ligne lorsqu'un texte est posé :
-- Roblox centre la hauteur ascendante + descendante de la police sur la ligne (TextSize), mesuré sur un « H ».
function PodiumGlyphRules.baseline(textSize: number, font: Font): number
	local em = PodiumGlyphRules.emSize(textSize, font)
	return (textSize - (font.ascender - font.descender) * em) / 2 + font.ascender * em
end

-- Cette méthode permet de donner les avances cumulées d'une suite de lettres lorsqu'un texte est mesuré ou tronqué :
-- `pens[i]` = départ de la lettre i (crénage avec la précédente compris), `pens[#list + 1]` = largeur totale, en em.
local function pens(list: { string }, font: Font): { number }
	local result = {}
	local pen = 0
	for i, char in list do
		if i > 1 then
			pen += font.kerning[list[i - 1] .. char] or 0
		end
		result[i] = pen
		pen += font.glyphs[char].advance
	end
	result[#list + 1] = pen
	return result
end

-- Cette méthode permet de couper un texte trop large en finissant par « … » lorsque le titre tronque (TextTruncate
-- AtEnd) : garde le plus long début qui tient avec les points, espaces de fin retirés ; renvoie la suite de lettres.
local function truncate(list: { string }, font: Font, maxWidth: number): { string }
	local widths = pens(list, font)
	if widths[#list + 1] <= maxWidth then
		return list
	end
	local ellipsis = PodiumGlyphRules.ELLIPSIS
	local dots = font.glyphs[ellipsis]
	if not dots then
		return list
	end
	for n = #list - 1, 0, -1 do
		local kern = if n > 0 then font.kerning[list[n] .. ellipsis] or 0 else 0
		local stop = if n > 0 then widths[n] + font.glyphs[list[n]].advance else 0
		local space = n > 0 and font.glyphs[list[n]].sheet == nil -- espace ou espace insécable : pas avant « … »
		if n == 0 or (not space and stop + kern + dots.advance <= maxWidth) then
			local cut = table.move(list, 1, n, 1, {})
			table.insert(cut, ellipsis)
			return cut
		end
	end
	return { ellipsis }
end

-- Cette méthode permet de mettre en page les lettres d'un texte en image lorsqu'un gros titre change (texte, taille,
-- largeur) : `textSize` = TextSize du titre, `maxWidth` = largeur de sa boîte si le titre tronque. nil si une lettre
-- manque à la planche (repli sur le texte natif).
function PodiumGlyphRules.layout(text: string, font: Font, textSize: number, maxWidth: number?): Layout?
	if not PodiumGlyphRules.covers(text, font) then
		return nil
	end
	local em = PodiumGlyphRules.emSize(textSize, font)
	local list = chars(text) :: { string }
	if maxWidth and maxWidth > 0 then
		list = truncate(list, font, maxWidth / em)
	end
	local starts = pens(list, font)
	local baseline = PodiumGlyphRules.baseline(textSize, font)
	local scale = em / font.em
	local items: { Placed } = {}
	for i, char in list do
		local glyph = font.glyphs[char]
		if glyph.sheet then
			table.insert(items, {
				char = char,
				sheet = glyph.sheet :: number,
				rectX = glyph.x :: number,
				rectY = glyph.y :: number,
				rectW = glyph.w :: number,
				rectH = glyph.h :: number,
				x = (starts[i] + (glyph.left :: number)) * em,
				y = baseline + (glyph.top :: number) * em,
				w = (glyph.w :: number) * scale,
				h = (glyph.h :: number) * scale,
			})
		end
	end
	return { items = items, width = starts[#list + 1] * em, height = textSize, text = table.concat(list) }
end

-- Cette méthode permet de donner le décalage d'un contenu dans sa boîte lorsqu'il est aligné comme un TextLabel
-- (« Left »/« Top », « Center », « Right »/« Bottom ») ; un contenu plus large déborde du côté opposé à l'alignement.
function PodiumGlyphRules.alignOffset(alignment: string, box: number, content: number): number
	if alignment == "Center" then
		return (box - content) / 2
	elseif alignment == "Right" or alignment == "Bottom" then
		return box - content
	end
	return 0
end

return PodiumGlyphRules
