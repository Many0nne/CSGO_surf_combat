--!strict
-- Arrêt d'un balayage du personnage devant un contact (#667), comme la trace de Source (CM_ClipBoxToBrush,
-- DIST_EPSILON) : la boîte s'arrête à une marge du plan touché mesurée le long de la normale de ce plan, pas le long du
-- mouvement. Avec la marge prise le long du mouvement, un mouvement presque parallèle à une rampe de surf finissait à
-- quelques dix-millièmes de stud de la face (marge × cosinus de l'angle) et accrochait l'arête de la pièce suivante
-- d'une face faite de plusieurs pièces à fleur (0,0002 à 0,0005 stud plus haute), avec une fausse normale d'arête.

local SweepStop = {}

-- Cette méthode permet de donner la distance à parcourir le long du mouvement jusqu'à un contact (hitDistance), lorsqu'on
-- veut s'arrêter à `skin` du plan touché le long de sa normale ; 0 si on en est déjà plus près (Source : fraction 0).
function SweepStop.distance(hitDistance: number, moveDir: Vector3, normal: Vector3, skin: number): number
	local into = -moveDir:Dot(normal)
	if into <= 1e-6 then
		-- contact rasant ou fuyant : pas de rapprochement du plan, on avance jusqu'au contact moins la marge (le long du
		-- mouvement, comme avant)
		return math.max(0, hitDistance - skin)
	end
	return math.max(0, hitDistance - skin / into)
end

return SweepStop
