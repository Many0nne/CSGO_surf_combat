-- WeaponConfig.luau
-- Shared weapon definitions and defaults

local WeaponConfig = {}

-- Portée (studs) du rayon des armes à distance, tirée par le client (HitscanSystem) et vérifiée par le serveur
-- (ShotRules.checkDistance, avec une marge) : un tir légitime n'est jamais refusé pour sa distance (#174).
WeaponConfig.HITSCAN_RANGE = 2048

-- Cadence de l'AWP (`cycletime` 1,455 s de CS:GO, items_game.txt ; 41 coups/min) : écart entre deux tirs, côté client
-- (WeaponSystem) comme côté serveur (Validator, ShotRules, ShotRelayRules), et verrou d'action du tir (#221, #404).
local AWP_FIRE_DELAY = 1.455

-- MIASMA (#694) : verrou et cadence = durée des pistes validées (attaque 1 : 56 images à 30 i/s ; coup lourd : 66
-- images), la lame ne revenant à la tenue qu'à la dernière image (exception à la règle des verrous CS:GO ci-dessous).
local MIASMA_SHOOT_TIME = 56 / 30
local MIASMA_STAB_TIME = 66 / 30

-- Verrous d'action (#404) : ils reprennent les valeurs de CS:GO et ne dépendent pas de la longueur des pistes. Une piste
-- plus longue que son verrou est coupée par l'action suivante (tir, lunette), comme dans CS:GO.
--   EquipTime : arme inutilisable après la sortie (AWP : séquence draw, 1,267 s, `m_flDeployDuration` de CS2 ;
--               couteaux : 1 s codé en dur pour tous les couteaux, `hardcoded_knife_deploy_time` de weapon_knife.cpp ;
--               exception assumée : la M9 sort en 0,8 s, piste Equip accélérée à ×1,25 (EquipAnimSpeed), comme MIASMA).
--   EquipAnimSpeed : vitesse de lecture de la piste Equip (1 sans ce champ), pour que le verrou suive la piste.
-- Pas de chargeur ni de rechargement : seule la cadence (FireDelay) limite les tirs.

WeaponConfig.Weapons = {
	AWP = {
		Name = "AWP",
		-- Fiche de la vitrine du menu (#112) : catégorie en capitales (string.upper ignore les accents), et précision
		-- affichée de 0 à 1 (la dispersion n'est pas simulée)
		Category = "FUSIL DE PRÉCISION",
		Accuracy = 0.9,
		Damage = 115,
		RPM = 41,
		FireDelay = AWP_FIRE_DELAY, -- seconds between shots
		Penetration = 250, -- TODO: implement penetration handling
		-- Recommended run speed multiplier while holding this weapon (client-side).
		-- Not a fixed game-units value; movement system multiplies wishspeed by this.
		RunSpeedMultiplier = 0.75,
		EquipTime = 1.267, -- 38 images à 30 i/s (CS:GO) : le tir ou la lunette coupe la fin de la piste Equip (1,58 s)
		-- Verrou d'action (#221) = cadence : le tir suivant coupe la fin de la piste Shoot (1,63 s)
		ShootAnimTime = AWP_FIRE_DELAY,
		HasScope = true,
		-- Touche F : pivot de profil puis arme dressée (référence CS2, 5 s), purement visuel, interrompu par une attaque ;
		-- refusé lunette active (l'inspection exige l'état IDLE).
		InspectAnimation = "Inspect",
		ScopeFov1 = 40,
		ScopeFov2 = 10,
		ScopeTweenTime = 0.1,
		-- Clic droit tenu : la lunette passe au zoom suivant toutes les 0,3 s (délai entre deux zooms de CS:GO), en boucle
		-- (#473) ; des clics successifs ne sont pas bornés par ce délai.
		ScopeRepeatDelay = 0.3,
		-- Modèle 3e personne (#5, #107) : échelle du clone du viewmodel, grip (CFrame de la poignée dans le
		-- repère de la main) et tenue du haut du corps (cf. WeaponThirdPerson.POSES).
		-- Tenue F1 : main droite sur la poignée pistolet (grip généré par tools/anim/poses3p/export_pose.js) ;
		-- échelle 0,7 (7,1 studs) : la crosse disparaît dans l'épaule, l'arme doit rester lisible de loin.
		-- Modèle de #403 : position recalée du déplacement du centre de la Handle (boîtier), même point de l'arme dans la
		-- main (1,38 ; -0,66 du repère de assets/awp/build_awp.py, sur la poignée à trou de pouce).
		ThirdPerson = {
			Scale = 0.7,
			Grip = CFrame.new(
				0.24144,
				-0.97118,
				-0.12468,
				0.55516,
				-0.547,
				0.62657,
				-0.80806,
				-0.53317,
				0.25051,
				0.19704,
				-0.64538,
				-0.73801
			),
			Pose = "Rifle",
		},
		-- Douille chez les autres (#237, CasingEjection) : délai (s) entre le tir relayé et l'éjection, instant du
		-- marqueur Eject de la piste Shoot (culasse en arrière, keyframe de 0,817 s). Sans ce champ : pas de douille 3P.
		CasingEjectDelay = 0.82,
		AnimationSounds = {
			Equip = { "Bolt", "Draw" },
			Shoot = { "Shoot", "Bolt" },
			Zoom = { "ZoomIn", "ZoomOut" },
			Inspect = {},
		},
		-- Tir entendu par les autres joueurs (#156, ShotSoundRules) : son "Shoot" du viewmodel en 3D sur l'arme 3P du
		-- tireur, plein jusqu'à RollOffMinDistance studs puis en 1/distance, coupé à RollOffMaxDistance (portée du
		-- tir : l'AWP s'entend de loin, -20 dB à 400 studs).
		RemoteShotSound = {
			Sound = "Shoot",
			RollOffMinDistance = 40,
			RollOffMaxDistance = 2048,
		},
	},
	M9Bayonet = {
		Name = "M9 Bayonet",
		Category = "COUTEAU",
		Accuracy = 0.7,
		Damage = 50,
		RPM = 150,
		-- Cadences CS:GO du clic gauche (weapon_knife.cpp) : 0,4 s après un coup dans le vide, 0,5 s après un coup qui
		-- touche ; l'estoc attend 0,5 s après une taille, touchée ou non.
		FireDelay = 0.4,
		HitFireDelay = 0.5,
		SecondaryDelay = 0.5,
		Penetration = 0,
		RunSpeedMultiplier = 1.0,
		-- Piste Equip de 1 s jouée à ×1,25 = 0,8 s ; le verrou suit la piste (on frappe dès la fin de la sortie)
		EquipTime = 0.8,
		EquipAnimSpeed = 1.25,
		ShootAnimTime = 0.4, -- verrou d'action : le coup suivant coupe la fin de la piste (0,7 s)
		ShootAnimations = { "Shoot", "Shoot2" }, -- slashs du clic gauche, joués en alternance
		AttackFadeTime = 0, -- les coups partent sans fondu : la piste commence sur la pose de repos
		-- Clic droit : coup d'estoc, plus lourd et plus lent (dégâts et cadences CS:GO : 1 s dans le vide, 1,1 s touché,
		-- pour les deux clics).
		SecondaryAttack = { Animation = "Stab", Damage = 65, FireDelay = 1, HitFireDelay = 1.1, AnimTime = 1 },
		InspectAnimation = "Inspect", -- touche F : purement visuel, interrompu par une attaque
		IsMelee = true,
		MeleeRange = 7.5,
		BackstabMultiplier = 2,
		-- Mesh unique dans le repère de la Handle : +Z = axe du couteau (vers la pointe), +X = tranchant.
		-- Son origine est le centre du mesh : le centre du manche est à 1,21 stud derrière (Z = -1,21 × Scale).
		-- Tenue C1 (#107) : lame dans l'axe de l'avant-bras, pointe relevée de 15°, tranchant vers le bas ; échelle 1
		-- pour que la lame dépasse nettement du poing (1,59 stud). Grip généré par tools/anim/poses3p/export_pose.js.
		ThirdPerson = {
			Scale = 1,
			Grip = CFrame.new(0, -1.16877, -0.31317, 0, -1, 0, -0.25882, 0, -0.96593, 0.96593, 0, -0.25882),
			Pose = "Melee",
		},
		AnimationSounds = {
			Equip = { "Equip" },
			Shoot = {},
			Shoot2 = {},
			Stab = {},
			Inspect = {},
		},
	},
	-- Karambit (#695) : mêmes dégâts, cadences et portée que la M9, modèle et animations propres
	-- (assets/karambit_knife). Réservé à l'admin pour l'instant (InventoryRules).
	Karambit = {
		Name = "Karambit",
		Category = "COUTEAU",
		Accuracy = 0.7,
		Damage = 50,
		RPM = 150,
		FireDelay = 0.4, -- cadences du clic gauche, comme la M9
		HitFireDelay = 0.5,
		SecondaryDelay = 0.5,
		Penetration = 0,
		RunSpeedMultiplier = 1.0,
		EquipTime = 1, -- 1 s, valeur CS:GO des couteaux
		ShootAnimTime = 0.4, -- verrou d'action, comme la M9
		ShootAnimations = { "Shoot", "Shoot2" }, -- coups du clic gauche, joués en alternance
		AttackFadeTime = 0, -- les coups partent sans fondu : la piste commence sur la pose de repos
		-- Clic droit : estoc, mêmes dégâts et cadence que l'estoc de la M9.
		SecondaryAttack = { Animation = "Stab", Damage = 65, FireDelay = 1, HitFireDelay = 1.1, AnimTime = 1 },
		InspectAnimation = "Inspect", -- touche F : purement visuel, interrompu par une attaque
		IsMelee = true,
		MeleeRange = 7.5,
		BackstabMultiplier = 2,
		-- Handle = manche, origine au centre de sa boîte ; repère de mesh de l'ancien Ka-Bar (pointe -Z, dos +Y).
		-- Prise inversée reprise du viewmodel (#695, A1) : le manche traverse le poing (axe Z de la main), anneau côté
		-- pouce (en haut), lame sous le poing et recourbée vers l'avant ; couteau avancé de 0,45 au bout des doigts. Rotation =
		-- avant-bras fin → main R15 (X → -Z, Y → Y, Z → X) appliquée à la prise du viewmodel (assets/karambit_viewmodel).
		-- Position : celle de l'ancien modèle, plus l'écart entre les centres des deux `Handle` (le manche ne bouge pas).
		ThirdPerson = {
			Scale = 1,
			Grip = CFrame.new(
				-0.00393,
				-0.43413,
				-0.19277,
				-0.99503,
				-0.09851,
				-0.01482,
				-0.08974,
				0.95099,
				-0.2959,
				0.04324,
				-0.2931,
				-0.9551
			),
			Pose = "Melee",
		},
		AnimationSounds = {
			Equip = { "Equip" },
			Shoot = {},
			Shoot2 = {},
			Stab = {},
			Inspect = {},
		},
	},
	-- MIASMA (#694) : épée à l'œil, dégâts de la M9. Coups lents et pesés (assets/miasma_viewmodel) : chaque verrou est
	-- la durée de sa piste validée, la lame ne revient à la tenue qu'à la dernière image (attaque 1 : dégâts à 0,63 s,
	-- piste de 1,87 s ; coup lourd : 0,90 s, 2,20 s). Valeurs provisoires, à juger en jeu. Rotation de vue des coups et de
	-- l'Inspect : WeaponViewTables (ViewKick) ; murmures de l'Inspect : InspectWhisperRules. Réservé à l'admin.
	Miasma = {
		Name = "MIASMA",
		Category = "COUTEAU",
		Accuracy = 0.7,
		Damage = 50, -- comme la M9
		RPM = 32, -- 60 / 1,867 s
		FireDelay = MIASMA_SHOOT_TIME,
		HitFireDelay = MIASMA_SHOOT_TIME,
		SecondaryDelay = MIASMA_SHOOT_TIME, -- le clic droit attend aussi la fin du clic gauche
		Penetration = 0,
		RunSpeedMultiplier = 1.0,
		EquipTime = 0.93, -- sortie A4 (1,20 s) : l'arme arrive en tenue R2 à 0,93 s, le reste est le tassement
		ShootAnimTime = MIASMA_SHOOT_TIME,
		ShootAnimations = { "Shoot", "Shoot2" }, -- même attaque pour l'instant : le second coup reste à décider
		AttackFadeTime = 0, -- les pistes partent de la tenue R2, pose de repos du rig
		SecondaryAttack = {
			Animation = "Stab",
			Damage = 65, -- comme la M9
			FireDelay = MIASMA_STAB_TIME,
			HitFireDelay = MIASMA_STAB_TIME,
			AnimTime = MIASMA_STAB_TIME,
		},
		InspectAnimation = "Inspect",
		IsMelee = true,
		MeleeRange = 7.5,
		BackstabMultiplier = 2,
		-- Handle = Bande du manche (repère de l'arme : pointe à -Y, dos à +X, face de l'œil à +Z). Prise de la M9 recalée :
		-- centre du manche dans la main, pointe dans la même direction que celle de la M9 (Grip_M9 · (0, 0, -1,21) · Q).
		ThirdPerson = {
			Scale = 0.6,
			Grip = CFrame.new(0, 0, 0, 0, 0, 1, 0.25882, 0.96593, 0, -0.96593, 0.25882, 0),
			Pose = "Melee",
		},
		AnimationSounds = {
			Equip = {},
			Shoot = {},
			Shoot2 = {},
			Stab = {},
			Inspect = {},
		},
	},
	-- Balisong (#725) : mêmes dégâts, cadences et portée que la M9, modèle NOX (assets/balisong_knife) et animations
	-- propres (tools/anim/balisong), manches et lame articulés. Réservé à l'admin pour l'instant (InventoryRules).
	Balisong = {
		Name = "Balisong",
		Category = "COUTEAU",
		Accuracy = 0.7,
		Damage = 50,
		RPM = 150,
		FireDelay = 0.4, -- cadences du clic gauche, comme la M9
		HitFireDelay = 0.5,
		SecondaryDelay = 0.5,
		Penetration = 0,
		RunSpeedMultiplier = 1.0,
		EquipTime = 1, -- 1 s, valeur CS:GO des couteaux
		ShootAnimTime = 0.4, -- verrou d'action, comme la M9
		ShootAnimations = { "Shoot", "Shoot2" }, -- coups du clic gauche, joués en alternance
		AttackFadeTime = 0, -- les coups partent sans fondu : la piste commence sur la pose de repos
		-- Clic droit : estoc, mêmes dégâts et cadence que l'estoc de la M9.
		SecondaryAttack = { Animation = "Stab", Damage = 65, FireDelay = 1, HitFireDelay = 1.1, AnimTime = 1 },
		InspectAnimation = "Inspect", -- touche F : purement visuel, interrompu par une attaque
		IsMelee = true,
		MeleeRange = 7.5,
		BackstabMultiplier = 2,
		-- Handle invisible au milieu des pivots, repère du Model publié (pointe -Z, dos +Y). Grip = celui de la M9 suivi
		-- de la prise du viewmodel (origine 0,72 devant la main sur l'axe de la M9, lame tournée tranchant vers le bas).
		ThirdPerson = {
			Scale = 1,
			Grip = CFrame.new(0, -0.4733, -0.12682, 1, 0, 0, 0, 0.25882, 0.96593, 0, -0.96593, 0.25882),
			Pose = "Melee",
		},
		AnimationSounds = {
			Equip = { "Equip" },
			Shoot = {},
			Shoot2 = {},
			Stab = {},
			Inspect = {},
		},
	},
}

-- Types d'attaque de mêlée envoyés par le client dans le remote MeleeDamage : le serveur en déduit dégâts et cadence.
WeaponConfig.AttackKind = {
	PRIMARY = "primary",
	SECONDARY = "secondary",
}

-- Cette méthode permet de lire les dégâts et la cadence d'une attaque de mêlée qui touche lorsque le serveur valide un
-- coup (il ne voit que les coups qui touchent) ; nil si l'arme n'est pas une arme de mêlée ou n'a pas cette attaque.
function WeaponConfig.getMeleeAttack(cfg: any, attackKind: any): (number?, number?)
	if not cfg.IsMelee then
		return nil, nil
	end
	if attackKind == WeaponConfig.AttackKind.PRIMARY then
		return cfg.Damage, cfg.HitFireDelay or cfg.FireDelay
	end
	local secondary = cfg.SecondaryAttack
	if attackKind == WeaponConfig.AttackKind.SECONDARY and secondary then
		return secondary.Damage, secondary.HitFireDelay or secondary.FireDelay
	end
	return nil, nil
end

-- Cette méthode permet de calculer, après une attaque de mêlée, les délais (s) avant le prochain clic gauche et le
-- prochain clic droit lorsque le client lance un coup (hit faux) puis apprend qu'il a touché (hit vrai), comme CS:GO.
function WeaponConfig.meleeCooldowns(cfg: any, attackKind: any, hit: boolean): (number, number)
	local secondary = cfg.SecondaryAttack
	local isSecondary = attackKind == WeaponConfig.AttackKind.SECONDARY and secondary ~= nil
	local delay = if isSecondary then secondary.FireDelay else cfg.FireDelay
	if hit then
		-- Même délai que celui du serveur, qui ne voit que les coups qui touchent
		local _, hitDelay = WeaponConfig.getMeleeAttack(cfg, attackKind)
		delay = hitDelay or delay
	end
	if isSecondary then
		return delay, delay
	end
	return delay, math.max(delay, cfg.SecondaryDelay or delay)
end

-- Fondu (s) d'un coup qui coupe l'Inspect : la piste du coup part du repos, alors que l'Inspect tient le couteau loin
-- de lui (430 à 690 px sur le Karambit) ; sans fondu, la main sautait au repos en une image (#695).
WeaponConfig.INSPECT_CUT_FADE = 0.12

-- Cette méthode permet de choisir le fondu d'entrée d'un coup lorsqu'il part : celui de l'arme (AttackFadeTime, nil =
-- défaut de Roblox) au repos, INSPECT_CUT_FADE seulement s'il coupe une inspection en cours.
function WeaponConfig.attackFadeTime(cfg: any, inspecting: boolean): number?
	if inspecting then
		return WeaponConfig.INSPECT_CUT_FADE
	end
	return cfg.AttackFadeTime
end

return WeaponConfig
