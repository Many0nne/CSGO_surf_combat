-- Pose de profil d'une arme (#429) : repère commun aux rendus qui montrent une arme à plat, vignettes et cartes
-- (UIKit.weaponSilhouette) (cartes et rendus du shop). Repère rendu : X vers la pointe (à droite
-- de l'image), Y vers le haut de l'arme, Z vers celui qui regarde (face montrée). Avant, chaque rendu orientait l'arme
-- par les axes de sa boîte sans fixer le sens : l'aperçu tournait l'arme de 180° par rapport à la vignette (M9 pointe
-- à droite en vignette, à gauche en aperçu ; AWP l'inverse), mesuré dans Studio.
local WeaponProfile = {}

-- Référence par viewmodel : pièce dont les axes suivent ceux de l'arme, et, dans le repère de cette pièce, direction
-- de la pointe (ou de la bouche) et du haut (lunette, dos de lame). Vecteurs d'axe unitaires, perpendiculaires.
-- Choix de l'utilisateur (#429) : pointe à droite partout. Le M9 garde la face de ses vignettes d'avant ; l'AWP garde
-- celle de l'aperçu (marquages des skins lisibles), ses vignettes ont changé de flanc.
-- Chaque viewmodel doit avoir sa référence, MeshPart visible enfant direct (contrôlé par tools/rbxm/verify_place.luau) :
-- sans elle, le sens dépend des axes de la première pièce clonée.
-- `mirror` : comment montrer l'arme dans un rendu « vu de l'autre face » (UIKit.weaponSilhouette `mirrored`, pointe
-- à gauche) : « back » (défaut) tourne la caméra sur l'autre flanc ; « front » garde la face montrée, pointe à
-- droite ; « roll » garde la face et tourne l'image d'un demi-tour, pointe à gauche (arme dont l'autre flanc est nu :
-- MIASMA, #802).
export type Mirror = "back" | "front" | "roll"
export type Reference = { part: string, tip: Vector3, up: Vector3, mirror: Mirror? }
WeaponProfile.REFERENCES = {
	AWP = { part = "Barrel", tip = Vector3.new(1, 0, 0), up = Vector3.new(0, 1, 0) },
	-- Balisong (#725) : Model publié (pointe à -Z local, dos à +Y) ; Handle invisible au pivot, d'où la lame
	Balisong = { part = "Blade", tip = Vector3.new(0, 0, -1), up = Vector3.new(0, 1, 0) },
	-- Karambit (#695) : repère d'export de l'ancien Ka-Bar (pointe à -Z local, dos à +Y), Handle = plaquettes
	Karambit = { part = "Handle", tip = Vector3.new(0, 0, -1), up = Vector3.new(0, 1, 0) },
	M9Bayonet = { part = "Handle", tip = Vector3.new(0, 0, 1), up = Vector3.new(1, 0, 0) },
	-- MIASMA (#694) : repère de l'arme (miasma.json), Handle = Bande du manche ; pointe à -Y, dos à +X : face de l'œil vue
	-- Retour de l'utilisateur (#802) : vue de l'autre flanc, l'épée était « retournée » (dos nu, sans l'œil) ; choix de
	-- l'utilisateur : face à l'œil, pointe à gauche comme les autres armes, image tournée d'un demi-tour
	Miasma = { part = "Handle", tip = Vector3.new(0, -1, 0), up = Vector3.new(1, 0, 0), mirror = "roll" },
} :: { [string]: Reference }

local warned: { [string]: boolean } = {} -- viewmodels déjà signalés sans pièce de référence (un avertissement chacun)

-- Cette méthode permet de donner la façon de montrer une arme vue « de l'autre face » (« back », « front » ou « roll »,
-- voir Reference) lorsqu'un rendu pointe à gauche est posé.
function WeaponProfile.mirrorOf(viewmodelName: string): Mirror
	local reference = WeaponProfile.REFERENCES[viewmodelName]
	return reference and reference.mirror or "back"
end

-- Cette méthode permet de donner le repère de profil et l'étendue (X longueur, Y hauteur, Z épaisseur) d'une arme de boîte
-- `box`, `size` lorsqu'un rendu la pose ; sans référence : axes triés par longueur, X = Y × Z (vignettes d'avant #429).
function WeaponProfile.frame(box: CFrame, size: Vector3, reference: Reference?): (CFrame, Vector3)
	if reference then
		local face = reference.tip:Cross(reference.up)
		local extents =
			Vector3.new(math.abs(reference.tip:Dot(size)), math.abs(reference.up:Dot(size)), math.abs(face:Dot(size)))
		local tip = box:VectorToWorldSpace(reference.tip)
		local up = box:VectorToWorldSpace(reference.up)
		return CFrame.fromMatrix(box.Position, tip, up, tip:Cross(up)), extents
	end
	local axes = {
		{ length = size.X, dir = box.RightVector },
		{ length = size.Y, dir = box.UpVector },
		{ length = size.Z, dir = box.LookVector },
	}
	table.sort(axes, function(a, b)
		return a.length > b.length
	end)
	local up, face = axes[2].dir, axes[3].dir
	return CFrame.fromMatrix(box.Position, up:Cross(face), up, face),
		Vector3.new(axes[1].length, axes[2].length, axes[3].length)
end

-- Cette méthode permet de donner le repère de profil, la boîte et l'étendue d'une arme reconstruite lorsqu'un rendu la
-- pose ; la boîte suit la pièce de référence (PrimaryPart prêtée puis rendue, pivot compris), sinon la première pièce.
function WeaponProfile.of(model: Model, viewmodelName: string): (CFrame, CFrame, Vector3)
	local reference = WeaponProfile.REFERENCES[viewmodelName]
	local part = reference and model:FindFirstChild(reference.part)
	local measured = if part and part:IsA("BasePart") then reference else nil
	if reference and not measured and not warned[viewmodelName] then
		-- pièce renommée ou retirée du viewmodel : le sens de l'arme redevient celui de sa première pièce
		warned[viewmodelName] = true
		warn(`[WeaponProfile] {viewmodelName} : pièce de référence {reference.part} absente, sens non garanti`)
	end
	local primary, pivot = model.PrimaryPart, model.WorldPivot
	if measured then
		model.PrimaryPart = part :: BasePart
	end
	local box, size = model:GetBoundingBox()
	if measured then
		model.PrimaryPart = primary
		model.WorldPivot = pivot
	end
	local profile, extents = WeaponProfile.frame(box, size, measured)
	return profile, box, extents
end

return WeaponProfile
