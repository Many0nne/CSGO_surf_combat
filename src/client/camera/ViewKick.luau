-- Rotation de vue des pistes d'arme (#694, MIASMA) : pendant une piste qui a une table (WeaponViewTables), la caméra
-- tourne d'après la table lue au temps de la piste (TimePosition), composée à droite de la visée du joueur ; le
-- viewmodel, posé sur la caméra juste après (ViewmodelSystem), tourne avec elle, comme dans les rendus validés. Une piste
-- finie ou coupée laisse sa rotation revenir à zéro en fondu (ViewKickRules.RESIDUAL_FADE). La visée du joueur (yaw,
-- pitch de FPSCamera) n'est jamais modifiée : `aim` retire la rotation pour les coups (MeleeHitDetection).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ViewKickRules = require(ReplicatedStorage.Shared.ViewKickRules)
local WeaponViewTables = require(ReplicatedStorage.Shared.WeaponViewTables)

local ViewKick = {}

local active: { view: ViewKickRules.Table, track: AnimationTrack }? = nil
local current = CFrame.identity -- rotation appliquée à la dernière image (piste + résidu)
local residual = CFrame.identity -- rotation laissée par la dernière piste finie ou coupée
local residualAt = -math.huge

-- Cette méthode permet de laisser revenir à zéro, en fondu, la rotation en cours lorsque la piste qui la donnait finit
-- ou est coupée.
function ViewKick.release()
	active = nil
	residual = current
	residualAt = os.clock()
end

-- Cette méthode permet de suivre une piste du viewmodel lorsqu'elle démarre : sa table de vue si elle en a une
-- (viewmodel, nom de piste), sinon la rotation en cours revient seulement à zéro.
function ViewKick.start(viewmodelName: string, trackName: string, track: AnimationTrack)
	ViewKick.release()
	local view = ViewKickRules.find(WeaponViewTables, viewmodelName, trackName)
	if view then
		active = { view = view, track = track }
	end
end

-- Cette méthode permet de calculer la rotation de vue de l'image (appelée par FPSCamera à chaque image) : table de la
-- piste suivie au temps de la piste, composée avec le résidu de la piste précédente qui s'efface.
function ViewKick.update(): CFrame
	local kick = CFrame.identity
	local tracked = active
	if tracked then
		if tracked.track.IsPlaying then
			local rx, ry, rz = ViewKickRules.sample(tracked.view, tracked.track.TimePosition)
			kick = CFrame.fromEulerAnglesYXZ(rx, ry, rz)
		else
			ViewKick.release()
		end
	end
	local w = ViewKickRules.residualWeight(os.clock() - residualAt, ViewKickRules.RESIDUAL_FADE)
	if w > 0 then
		kick = CFrame.new():Lerp(residual, w) * kick
	end
	current = kick
	return kick
end

-- Cette méthode permet de retrouver la visée du joueur (sans la rotation de la piste) à partir du CFrame de la caméra
-- lorsqu'un coup cherche sa cible.
function ViewKick.aim(cameraCFrame: CFrame): CFrame
	return cameraCFrame * current:Inverse()
end

return ViewKick
