--!strict
-- Jointures entre pièces d'une même rampe de surf (#637). Le balayage du personnage (Blockcast d'une boîte alignée sur
-- les axes) accroche l'arête de la pièce suivante d'une rampe faite de facettes, et Roblox rend alors la normale d'un
-- contact arête contre arête (ex. (0,94 ; 0,33 ; 0)) au lieu de celle de la face : clippée contre elle, la vitesse
-- perdait ~35 % d'un coup tous les ~10 studs. Règles pures du choix de normale ; les requêtes sont dans WallSlide :
--   1. normale du Blockcast éloignée de la rampe en cours (suspect) ;
--   2. un rayon fin vers la rampe, au point touché, lit la vraie face : surfable et presque parallèle (faceMatches) ;
--   3. le même balayage relevé de quelques dixièmes au-dessus de la face ne touche plus rien ou touche plus loin
--      (liftOutcome) : c'était l'arête d'une pièce jointive, pas un obstacle. Un vrai mur reste touché à la même
--      distance et garde le traitement Source (clip).

local Config = require(game:GetService("ReplicatedStorage").Shared.MovementConfig)

local SurfSeam = {}

-- Normale du Blockcast déjà celle de la rampe en cours (écart < 2,6°) : rien à vérifier.
SurfSeam.ALIGNED_COS = 0.999
-- Pli maximal entre deux pièces d'une même rampe (20°) ; au-delà, c'est une autre rampe : traitement Source.
SurfSeam.MAX_FOLD_COS = math.cos(math.rad(20))
-- Hauteurs (studs, le long de la normale de la face) dont on relève le balayage pour passer au-dessus de l'arête.
SurfSeam.LIFTS = { 0.1, 0.3, 0.6 }
-- Un balayage relevé qui touche au moins aussi loin + cette marge n'est plus bloqué par l'arête.
SurfSeam.CLEAR_MARGIN = 0.05

-- Cette méthode permet de dire si une normale est celle d'une rampe de surf (ni marchable, ni mur).
function SurfSeam.isSurf(n: Vector3): boolean
	return n.Y >= Config.SURF_NORMAL_MIN and n.Y < Config.SURF_NORMAL_Y
end

-- Cette méthode permet de dire si la normale d'un Blockcast mérite d'être revérifiée lorsqu'on surfe une rampe
-- (surfRef : normale de la rampe en cours) : elle s'en écarte trop pour être sa face.
function SurfSeam.suspect(blockNormal: Vector3, surfRef: Vector3?): boolean
	return surfRef ~= nil and SurfSeam.isSurf(surfRef) and blockNormal:Dot(surfRef) < SurfSeam.ALIGNED_COS
end

-- Cette méthode permet de dire si un contact de Blockcast à normale marchable est une arête au milieu d'une rampe de
-- surf (couture ou pli concave, #667) lorsque deux rayons fins lisent la face sous le contact (underN) et juste devant
-- (aheadN) : rampe de surf des deux côtés, même plan ou pli de moins de 20°. Un vrai sol, une lèvre ou une crête
-- (la face devant plonge) gardent le traitement Source.
function SurfSeam.edgeInSurf(underN: Vector3?, aheadN: Vector3?): boolean
	return underN ~= nil and SurfSeam.isSurf(underN) and SurfSeam.faceMatches(aheadN, underN)
end

-- Cette méthode permet de dire si la face lue par le rayon fin prolonge la rampe en cours (surfable, pli de moins de
-- 20°).
function SurfSeam.faceMatches(faceNormal: Vector3?, surfRef: Vector3?): boolean
	if not faceNormal or not surfRef then
		return false
	end
	return SurfSeam.isSurf(faceNormal) and faceNormal:Dot(surfRef) >= SurfSeam.MAX_FOLD_COS
end

-- Cette méthode permet de dire, sans rampe en cours (atterrissage) ou quand elle ne correspond pas, si la face lue sous
-- un contact est une rampe de surf dont le Blockcast a rendu une autre normale (celle d'une arête).
function SurfSeam.faceUnder(faceNormal: Vector3?, blockNormal: Vector3): boolean
	if not faceNormal then
		return false
	end
	return SurfSeam.isSurf(faceNormal) and blockNormal:Dot(faceNormal) < SurfSeam.ALIGNED_COS
end

-- Cette méthode permet de donner la direction du mouvement ramenée dans le plan de la face (unitaire), lorsqu'on
-- cherche un vrai mur devant une jointure ; nil si le mouvement est perpendiculaire à la face.
function SurfSeam.alongFace(moveDir: Vector3, faceNormal: Vector3): Vector3?
	local along = moveDir - faceNormal * moveDir:Dot(faceNormal)
	if along.Magnitude < 1e-3 then
		return nil
	end
	return along.Unit
end

export type LiftOutcome = "clear" | "face" | "edge" | "blocked"

-- Cette méthode permet de classer le balayage relevé d'une jointure lorsqu'on veut passer au-dessus d'une arête :
-- "clear" rien touché, "face" vraie face plus loin, "edge" autre arête plus loin, "blocked" vrai obstacle.
function SurfSeam.liftOutcome(hitDist: number, liftedDist: number?, liftedSuspect: boolean): LiftOutcome
	if liftedDist == nil then
		return "clear"
	end
	if liftedDist <= hitDist + SurfSeam.CLEAR_MARGIN then
		return "blocked"
	end
	return if liftedSuspect then "edge" else "face"
end

-- Cette méthode permet de donner la vitesse sur la face suivante d'une jointure : clippée (ClipVelocity Source) si elle
-- rentre dans la face (pli concave), gardée sinon (même plan, ou pli convexe que la gravité et le recollage suivent).
function SurfSeam.slideOnFace(velocity: Vector3, faceNormal: Vector3): Vector3
	local into = velocity:Dot(faceNormal)
	if into >= 0 then
		return velocity
	end
	return velocity - faceNormal * into
end

return SurfSeam
