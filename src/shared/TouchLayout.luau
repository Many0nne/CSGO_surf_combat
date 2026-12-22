-- Placement des boutons tactiles (#781) : règle pure, sans Instance, testée par Lune (tests/specs/TouchLayout.spec.luau).
-- Chaque bouton est posé en cotes absolues depuis un bord de l'écran, dans le repère de la racine de TouchControls
-- (720 px de haut, ou plus haut sur un petit écran : échelle plancher 0,75). La grappe d'actions est à droite.
-- La zone sûre (encoche) est celle du ScreenGui (ScreenInsets = DeviceSafeInsets) : les cotes partent de son bord.
local TouchLayout = {}

export type Spec = {
	size: number, -- diamètre (px)
	right: number, -- distance du bord droit au centre
	-- Ancrage vertical : "top" = distance du bord haut au centre ; "mid" = décalage depuis la mi-hauteur
	anchor: "top" | "mid",
	y: number,
}

-- Diamètres inchangés par rapport à avant #781 ; seule la cote de ARME change.
TouchLayout.BUTTONS = {
	MENU = { size = 56, right = 50, anchor = "top", y = 50 },
	SCORES = { size = 56, right = 120, anchor = "top", y = 50 },
	-- ARME : sous MENU, à cote absolue du haut (avant : mi-hauteur - 170, qui remontait sur MENU sur petit écran)
	ARME = { size = 54, right = 40, anchor = "top", y = 112 },
	["VISÉE"] = { size = 60, right = 120, anchor = "mid", y = -70 },
	["ACCR."] = { size = 60, right = 240, anchor = "mid", y = 0 },
	TIR = { size = 100, right = 110, anchor = "mid", y = 40 },
	SAUT = { size = 76, right = 230, anchor = "mid", y = 110 },
} :: { [string]: Spec }

-- Cette fonction permet de donner la position d'un bouton (UDim2 du centre) lorsque TouchControls le crée.
function TouchLayout.position(spec: Spec): UDim2
	return UDim2.new(1, -spec.right, if spec.anchor == "top" then 0 else 0.5, spec.y)
end

-- Cette fonction permet de donner le centre d'un bouton (px de la racine) lorsque la racine fait `width` x `height`.
function TouchLayout.center(spec: Spec, width: number, height: number): (number, number)
	return width - spec.right, if spec.anchor == "top" then spec.y else height / 2 + spec.y
end

-- Cette fonction permet de savoir si deux boutons ronds se recouvrent lorsque la racine fait `width` x `height`.
function TouchLayout.overlap(a: Spec, b: Spec, width: number, height: number): boolean
	local ax, ay = TouchLayout.center(a, width, height)
	local bx, by = TouchLayout.center(b, width, height)
	local distance = math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
	return distance < (a.size + b.size) / 2
end

return TouchLayout
