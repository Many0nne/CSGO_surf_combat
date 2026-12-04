--!strict
-- WallSlide v2 : portage de CGameMovement::TryPlayerMove (Source/Momentum) adapté aux
-- contraintes Roblox :
--   * Sous-pas (substepping) : Source tourne à 64-128 tick sur des faces planes ; à 60 fps
--     et 150+ u/s on parcourt > 1 rayon par frame, ce qui sur une rampe COURBE fait dépasser
--     la corde au-delà de la surface (séparation ou enfoncement). On découpe donc le mouvement
--     en sweeps <= ~0.5 rayon : aucune corde ne peut dépasser la courbure ni tunneler.
--   * Snap de surface : équivalent du ground-snap de Source. On recolle la capsule à la rampe
--     en sondant DEPUIS L'EXTÉRIEUR (sinon Roblox ignore les casts qui démarrent dans une part).

local CollisionGroups = require(game:GetService("ReplicatedStorage").Shared.CollisionGroups)
local Config = require(game:GetService("ReplicatedStorage").Shared.MovementConfig)
local PhysicsUtils = require(game:GetService("ReplicatedStorage").Shared.PhysicsUtils)
local SurfSeam = require(script.Parent.SurfSeam)
local SweepStop = require(script.Parent.SweepStop)
local function dbg(...)
	if Config.MOVE_DEBUG then
		print("[WS]", ...)
	end
end

local SURF_THRESHOLD = 0.7
local MAX_BUMPS = 4
local MAX_CLIP_PLANES = 5
local SKIN = 0.015
local PUSH_OUT = 20.0 -- "a surfer cries"
local MAX_SUBSTEPS = 48 -- couvre ~680 u/s meme a dt = MAX_DT, au-dessus du plafond serveur de 450 (#212)
local MAX_DT = 1 / 30 -- borne les sauts apres lag spike
local STEP_FACTOR = 0.5 -- longueur max d'un sweep = STEP_FACTOR * radius
local SNAP_OUT = 0.6 -- distance (en rayons) au-dessus de la surface d'ou l'on sonde
local SNAP_IN = 1.4 -- distance (en rayons) vers la surface
local SNAP_MAX = 1.0 -- decalage max (en rayons) qu'un snap peut appliquer
local LEAVE_SPEED = 0 -- au-dela de cette vitesse SORTANTE, on ne recolle pas (saut/ejection)
local SEAM_AHEAD = 0.25 -- (studs) le rayon de verification d'une jointure lit la face un peu au-dela du point touche
local SEAM_PROBE = 1.0 -- (studs) le rayon part de cette hauteur au-dessus du point touche et descend d'autant dessous
local SEAM_CLEAR = 0.1 -- (studs) hauteur au-dessus de la face du rayon qui cherche un vrai mur devant une jointure
local SEAM_BACK = 0.5 -- (studs) ce rayon part d'autant en arriere du point touche

-- Sonde de pénétration unique pour tous les personnages d'un même monde (#139) : elle est replacée juste avant chaque
-- requête, et chaque instance l'exclut de ses propres OverlapParams. Une sonde par monde (Workspace, et WorldModel
-- d'une copie de map pour la simulation des rampes du plan des bots, #605) : GetPartsInPart demande une sonde du monde.
local penProbes: { [WorldRoot]: BasePart } = {}

-- Cette méthode permet de rendre la sonde de pénétration d'un monde lorsqu'un personnage y est préparé (créée au
-- premier appel, rangée dans ce monde).
local function penProbeOf(world: WorldRoot): BasePart
	local probe = penProbes[world]
	if not probe then
		local part = Instance.new("Part")
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Transparency = 1
		part.Name = "PenProbe"
		penProbes[world] = part
		probe = part
	end
	if probe.Parent ~= world then
		probe.Parent = world
	end
	return probe
end

local WallSlide = {}
WallSlide.__index = WallSlide
-- Passage des jointures de surf (#637). Toujours vrai en jeu ; la sonde du Huit (huit_probe.luau, retirée en #649) le coupait le temps
-- d'une mesure « avant », sur sa copie du module seulement : ne jamais le changer sur ReplicatedStorage.Shared.movement.
WallSlide.seamFix = true

export type WallSlide = typeof(setmetatable(
	{} :: { castParams: RaycastParams, penOP: OverlapParams, world: WorldRoot, penProbe: BasePart },
	WallSlide
))

local function penInfoRaw(self: WallSlide, pos: Vector3, radius: number, rtb: number, rtt: number): BasePart?
	local centerY = (rtt - rtb) * 0.5
	local penProbe = self.penProbe
	penProbe.Size = Vector3.new(radius * 2, rtt + rtb, radius * 2) * 0.9
	penProbe.CFrame = CFrame.new(pos + Vector3.new(0, centerY, 0))
	local parts = self.world:GetPartsInPart(penProbe, self.penOP)
	return parts[1]
end

-- Cette méthode permet de préparer le glissement le long des murs et rampes d'un personnage lorsqu'il apparaît (ses
-- pièces et la sonde exclues des requêtes) ; world : monde des requêtes (Workspace par défaut).
function WallSlide.new(character: Model, world: WorldRoot?): WallSlide
	local queryWorld: WorldRoot = world or workspace
	local penProbe = penProbeOf(queryWorld)
	local castParams = RaycastParams.new()
	castParams.FilterType = Enum.RaycastFilterType.Exclude
	castParams.FilterDescendantsInstances = { character, workspace.CurrentCamera }
	CollisionGroups.ignoreCharacters(castParams)
	local penOP = OverlapParams.new()
	penOP.FilterType = Enum.RaycastFilterType.Exclude
	penOP.FilterDescendantsInstances = { character, penProbe, workspace.CurrentCamera }
	CollisionGroups.ignoreCharactersOverlap(penOP)
	return setmetatable({ castParams = castParams, penOP = penOP, world = queryWorld, penProbe = penProbe }, WallSlide)
end

function WallSlide.penInfo(
	self: WallSlide,
	pos: Vector3,
	ci: { rootToTop: number, rootToBottom: number, radius: number }
): BasePart?
	return penInfoRaw(self, pos, ci.radius - 0.05, ci.rootToBottom, ci.rootToTop)
end

local function hullCast(
	self: WallSlide,
	pos: Vector3,
	radius: number,
	rtb: number,
	rtt: number,
	moveVec: Vector3
): RaycastResult?
	if moveVec.Magnitude < 1e-5 then
		return nil
	end
	local centerY = (rtt - rtb) * 0.5
	local cf = CFrame.new(pos + Vector3.new(0, centerY, 0))
	local size = Vector3.new(radius * 2, rtt + rtb, radius * 2)
	return self.world:Blockcast(cf, size, moveVec, self.castParams)
end

local function clipVelocity(vel: Vector3, normal: Vector3, overbounce: number): Vector3
	local backoff = vel:Dot(normal) * overbounce
	local out = vel - normal * backoff
	local adjust = out:Dot(normal)
	if adjust < 0 then
		out = out - normal * adjust
	end
	return out
end

-- Cette méthode permet de lire par un rayon fin (le long de -ref) la vraie face sous un contact de Blockcast,
-- lorsqu'on soupçonne une fausse normale d'arête ; rend sa normale si `accept` la retient.
local function seamFace(
	self: WallSlide,
	hit: RaycastResult,
	ref: Vector3,
	ahead: Vector3,
	center: Vector3,
	reach: number,
	accept: (Vector3) -> boolean
): Vector3?
	-- au point touché un peu en avant, au point même, puis sous le centre de la boîte
	local down = -ref * (SEAM_PROBE * 2)
	local starts = {
		hit.Position + ahead * SEAM_AHEAD + ref * SEAM_PROBE,
		hit.Position + ref * SEAM_PROBE,
	}
	for _, from in starts do
		local ray = self.world:Raycast(from, down, self.castParams)
		if ray and accept(ray.Normal) then
			return ray.Normal
		end
	end
	local ray = self.world:Raycast(center, -ref * reach, self.castParams)
	if ray and accept(ray.Normal) then
		return ray.Normal
	end
	return nil
end

-- Cette méthode permet de donner la distance du centre de la boîte à sa face la plus basse le long de -n, plus une
-- marge (portée du rayon de secours de seamFace).
local function boxReach(n: Vector3, radius: number, rtb: number, rtt: number): number
	return radius * (math.abs(n.X) + math.abs(n.Z)) + (rtt + rtb) * 0.5 * math.abs(n.Y) + SEAM_PROBE
end

-- Cette méthode permet de dire si un contact de Blockcast est l'arête d'une pièce jointive d'une rampe de surf (#637),
-- lorsque sa normale n'est pas celle de la rampe en cours ; rend face, position relevée, contact relevé et arête ou non.
local function passSeam(
	self: WallSlide,
	pos: Vector3,
	moveVec: Vector3,
	hit: RaycastResult,
	radius: number,
	rtb: number,
	rtt: number,
	surfRef: Vector3?
): (Vector3?, Vector3?, RaycastResult?, boolean)
	-- 1. Normale suspecte : non marchable, et pas celle de la rampe en cours. 2. Face lue sous le contact (seamFace),
	-- qui prolonge la rampe en cours, ou à l'atterrissage une rampe de surf sous la normale rendue. 3. Même balayage
	-- relevé au-dessus de la face (SurfSeam.LIFTS) : libre ou touché plus loin, c'était une arête ; touché à la même
	-- distance, vrai obstacle (traitement Source inchangé). Rendu : la normale de la face, la position relevée, le
	-- contact relevé (nil : voie libre) et s'il faut lui prêter la normale de la face (autre arête plus loin).
	local blockN = hit.Normal
	if not WallSlide.seamFix then
		return nil, nil, nil, false
	end
	local moveDir = moveVec.Unit
	if blockN.Y >= SURF_THRESHOLD then
		-- Normale marchable (#667) : arête d'une pièce jointive ou d'un pli concave (mesuré : (0 ; 0,73 ; -0,68) sur une
		-- face de normale (0,78 ; 0,63 ; 0)) si une rampe de surf est sous le contact et se prolonge juste devant (même plan
		-- ou pli de moins de 20°). Sinon traitement Source : vrai sol, lèvre, ou crête (biseau marchable dans Source).
		-- Face lue un peu en arrière du contact (au point même, le rayon tombe sur la tranche de la pièce suivante :
		-- mesuré, normale (-0,49 ; 0,85 ; 0,21) d'une pièce « surf »), puis un peu devant, dans son plan.
		local back = hit.Position - moveDir * SEAM_AHEAD + blockN * SEAM_PROBE
		local under = self.world:Raycast(back, -blockN * (SEAM_PROBE * 2), self.castParams)
		local underN = under and under.Normal
		local aheadN: Vector3? = nil
		-- sol ordinaire sous le contact : rejeté sans le second rayon
		local along: Vector3? = nil
		if underN and SurfSeam.isSurf(underN) then
			along = SurfSeam.alongFace(moveDir, underN)
		end
		if underN and along then
			local from = hit.Position + along * SEAM_AHEAD + underN * SEAM_PROBE
			local ahead = self.world:Raycast(from, -underN * (SEAM_PROBE * 2), self.castParams)
			aheadN = ahead and ahead.Normal
		end
		if not SurfSeam.edgeInSurf(underN, aheadN) then
			return nil, nil, nil, false
		end
	end
	local onRamp = surfRef ~= nil and SurfSeam.isSurf(surfRef)
	if onRamp and not SurfSeam.suspect(blockN, surfRef) then
		return nil, nil, nil, false -- la face même de la rampe en cours : cas courant, rien à vérifier
	end
	local center = pos + Vector3.new(0, (rtt - rtb) * 0.5, 0) + moveDir * hit.Distance
	local faceN: Vector3? = nil
	if onRamp then
		local ref = surfRef :: Vector3
		faceN = seamFace(self, hit, ref, moveDir, center, boxReach(ref, radius, rtb, rtt), function(n)
			return SurfSeam.faceMatches(n, ref)
		end)
	end
	if not faceN then
		-- Pas de rampe en cours (atterrissage) ou une autre : la face lue sous le contact, le long de la normale
		-- rendue, sert de référence si c'est une rampe de surf. Aussi pour une normale de mur : la fausse normale d'une
		-- arête peut être quasi horizontale (mesuré : (-1 ; 0,01 ; 0,02)) ; un vrai mur reste refusé (« blocked »).
		faceN = seamFace(self, hit, blockN, moveDir, center, boxReach(blockN, radius, rtb, rtt), function(n)
			return SurfSeam.faceUnder(n, blockN)
		end)
	end
	if not faceN then
		dbg("seam refused (no face)", "blockN=", hit.Normal, "surfRef=", surfRef)
		return nil, nil, nil, false
	end
	local face = faceN :: Vector3
	-- Rien ne dépasse de la face devant le contact : un rayon fin tiré le long de la face, juste au-dessus d'elle, passe
	-- au-dessus d'une arête de pièce jointive (dans le plan) mais touche un vrai mur (ex. au bout haut d'une rampe, où
	-- le relevé s'éloigne du mur et le ferait passer pour une arête).
	local along = SurfSeam.alongFace(moveDir, face)
	if along then
		local from = hit.Position + face * SEAM_CLEAR - along * SEAM_BACK
		local wall = self.world:Raycast(from, along * (SEAM_BACK + SEAM_PROBE), self.castParams)
		if wall and not SurfSeam.faceMatches(wall.Normal, face) then
			dbg("seam refused (wall ahead)", "blockN=", blockN, "wallN=", wall.Normal)
			return nil, nil, nil, false
		end
	end
	-- Premier relevé qui passe (rien, ou une vraie face plus loin) ; à défaut, le plus bas qui avance encore jusqu'à
	-- une autre fausse normale d'arête (on la traitera avec la normale de la face).
	local edgeLifted: Vector3?, edgeAgain: RaycastResult? = nil, nil
	for _, lift in SurfSeam.LIFTS do
		local lifted = pos + face * lift
		if penInfoRaw(self, lifted, radius - 0.05, rtb, rtt) then
			continue
		end
		local again = hullCast(self, lifted, radius, rtb, rtt, moveVec)
		-- Autre normale suspecte plus loin : traitée comme une arête (on avance jusqu'à elle avec la normale de la face).
		-- Si c'est en fait un vrai mur, le joueur s'y arrête et le bump suivant le trouve « blocked » : clip Source.
		local againEdge = again ~= nil and SurfSeam.suspect(again.Normal, face)
		local outcome = SurfSeam.liftOutcome(hit.Distance, again and again.Distance, againEdge)
		dbg("seam lift", "blockN=", hit.Normal, "faceN=", faceN, "lift=", lift, "outcome=", outcome)
		if outcome == "clear" or outcome == "face" then
			return faceN, lifted, again, false
		elseif outcome == "edge" and not edgeLifted then
			edgeLifted, edgeAgain = lifted, again
		end
	end
	if edgeLifted then
		return faceN, edgeLifted, edgeAgain, true
	end
	dbg("seam refused (still blocked)", "blockN=", hit.Normal, "faceN=", faceN, "dist=", hit.Distance)
	return nil, nil, nil, false
end

-- Step-up AERIEN : equivalent de StepupSystem (sol) pour l'etat airborne. En bhop, un rebord
-- quasi vertical (mur, PAS une rampe surf) a la jointure haut-de-rampe / element tue toute la
-- vitesse horizontale (ClipVelocity contre une normale Y~0) -> "coup de mur". Au sol on enjambe
-- ces rebords ; en l'air rien ne le faisait. On sonde donc : (1) degagement vers le haut sur
-- STEPUP_HEIGHT, (2) degagement vers l'avant a la hauteur surelevee, (3) surface MARCHABLE sous
-- le point sureleve+avance. Si OK, renvoie le yOffset a appliquer (on monte + on garde la vitesse).
local function airStepUp(
	self: WallSlide,
	origin: Vector3,
	horizDir: Vector3,
	radius: number,
	rtb: number,
	rtt: number
): number?
	if horizDir.Magnitude < 1e-3 then
		return nil
	end
	local up = Config.STEPUP_HEIGHT
	local fwd = horizDir.Unit * (radius + 0.3)
	-- 1. Peut-on monter de STEPUP_HEIGHT sans cogner un plafond ?
	if hullCast(self, origin, radius, rtb, rtt, Vector3.new(0, up, 0)) then
		return nil
	end
	-- 2. A la hauteur surelevee, l'avant est-il degage (le rebord est passe sous nous) ?
	local raised = origin + Vector3.new(0, up, 0)
	if hullCast(self, raised, radius, rtb, rtt, fwd) then
		return nil
	end
	-- 3. Surface marchable sous le point sureleve + avance ?
	local down = hullCast(self, raised + fwd, radius, rtb, rtt, Vector3.new(0, -(up + 0.5), 0))
	if not down or down.Normal.Y < Config.SURF_NORMAL_Y then
		return nil
	end
	-- Pas de borne basse (issue #7) : la boite a fond plat mord dans une rampe marchable et son
	-- arete avant accroche la face verticale du sol suivant, meme si ce sol ne depasse que de
	-- quelques mm. Les sous-pas restants (vy > 0) remontent ensuite les pieds a ~1 cm sous le
	-- rebord : avec une borne "> 0.05" le step-up etait refuse et toute l'horizontale perdue.
	local footY = origin.Y - rtb
	return PhysicsUtils.airStepOffset(down.Position.Y - footY, up, 0.05)
end

-- Collide-and-slide d'UN sous-pas. Renvoie (velocity, displacement, surfNormal?). surfRef : normale de la rampe
-- de surf en cours (jointures entre pièces, passSeam).
local function slideOnce(
	self: WallSlide,
	origin: Vector3,
	velocity: Vector3,
	dt: number,
	radius: number,
	rtb: number,
	rtt: number,
	surfRef: Vector3?
): (Vector3, Vector3, Vector3?)
	local primal = velocity
	local origVel = velocity
	local disp = Vector3.zero
	local found: Vector3? = nil
	local planes: { Vector3 } = {}
	local numplanes = 0
	local timeLeft = dt
	local pos = origin

	for _bump = 1, MAX_BUMPS do
		if velocity.Magnitude < 1e-5 then
			break
		end
		local moveVec = velocity * timeLeft
		if moveVec.Magnitude < 1e-5 then
			break
		end

		local hit = hullCast(self, pos, radius, rtb, rtt, moveVec)
		-- Jointure de surf (#637) : l'arête de la pièce suivante d'une rampe en facettes rend une fausse normale. Si
		-- c'en est une, on passe au-dessus (balayage relevé) au lieu de clipper la vitesse contre elle.
		local seamN: Vector3? = nil
		local edgeN: Vector3? = nil -- normale prêtée au contact relevé quand c'est encore une arête (plus loin)
		if hit then
			local faceN, lifted, again, edgeAgain = passSeam(self, pos, moveVec, hit, radius, rtb, rtt, surfRef)
			if faceN and lifted then
				disp += lifted - pos
				pos = lifted
				hit = again
				seamN = faceN
				surfRef = faceN
				if edgeAgain then
					edgeN = faceN
				end
			end
		end
		if not hit then
			if seamN then
				velocity = SurfSeam.slideOnFace(velocity, seamN)
				found = seamN
			end
			disp += moveVec
			break
		end

		local fullDist = moveVec.Magnitude
		local moveDir = moveVec.Unit

		-- Correction d'ARETE : le Blockcast accroche souvent l'arete de la jointure plat->rampe
		-- et renvoie une normale VERTICALE parasite (faux mur) alors que la vraie face est
		-- marchable. Un rayon fin le long du mouvement lit la vraie face : si elle est marchable,
		-- on glisse le long de la rampe (preserve la vitesse) au lieu de clipper contre un faux
		-- mur (ce qui tuait le bhop a la jointure). Vrais murs et surf (nY 0.3-0.7) inchanges.
		local hitNormal = edgeN or hit.Normal
		if not edgeN and hitNormal.Y < SURF_THRESHOLD then
			-- Rayon fin depuis le centre du joueur jusqu'a la face (le hit.Position du Blockcast
			-- est sur la boite balayee, decale d'un rayon ; on vise donc hit.Distance + radius).
			local probe = self.world:Raycast(pos, moveDir * (hit.Distance + radius + 0.5), self.castParams)
			if probe and probe.Normal.Y >= SURF_THRESHOLD then
				hitNormal = probe.Normal
			end
			dbg(
				"slideOnce edge",
				"bump=",
				_bump,
				"blockN=",
				hit.Normal,
				"probe=",
				probe and probe.Normal or "nil",
				"corrected=",
				hitNormal ~= hit.Normal,
				"finalN=",
				hitNormal
			)
		end

		-- Arrêt à SKIN du plan touché le long de sa normale (DIST_EPSILON de Source, #667) : le long du mouvement, un
		-- surfeur presque parallèle à la face s'en approchait à quelques dix-millièmes et accrochait les coutures. Comme
		-- dans Source, le plan d'arrêt est celui de la clip ; quand la normale a été corrigée (fausse normale d'arête
		-- remplacée par la face lue), on garde l'arrêt le long du mouvement : la clip contre la face ne rendrait pas la
		-- vitesse parallèle à la fausse normale, et le même contact rasant bloquerait chaque rebond.
		local moved = if hitNormal == hit.Normal
			then SweepStop.distance(hit.Distance, moveDir, hitNormal, SKIN)
			else math.max(0, hit.Distance - SKIN)
		if moved > 1e-4 then
			pos += moveDir * moved
			disp += moveDir * moved
			origVel = velocity
			numplanes = 0
			table.clear(planes)
			-- temps consommé = distance réellement parcourue (time_left -= time_left * fraction de Source)
			timeLeft -= timeLeft * (moved / fullDist)
		end

		found = hitNormal

		if numplanes >= MAX_CLIP_PLANES then
			dbg("slideOnce ZERO maxClipPlanes", "bump=", _bump, "numplanes=", numplanes)
			velocity = Vector3.zero
			break
		end
		numplanes += 1
		planes[numplanes] = hitNormal

		if numplanes == 1 then
			velocity = clipVelocity(origVel, planes[1], 1.0)
			origVel = velocity
		else
			local resolved = false
			for i = 1, numplanes do
				local cand = clipVelocity(origVel, planes[i], 1.0)
				local ok = true
				for j = 1, numplanes do
					if j ~= i and cand:Dot(planes[j]) < 0 then
						ok = false
						break
					end
				end
				if ok then
					velocity = cand
					resolved = true
					break
				end
			end
			if not resolved then
				if numplanes ~= 2 then
					dbg("slideOnce ZERO unresolved", "bump=", _bump, "numplanes=", numplanes)
					velocity = Vector3.zero
					break
				end
				if (planes[1] - planes[2]).Magnitude < 1e-3 then
					velocity =
						Vector3.new(origVel.X + PUSH_OUT * planes[1].X, velocity.Y, origVel.Z + PUSH_OUT * planes[1].Z)
					break
				end
				local crease = planes[1]:Cross(planes[2])
				if crease.Magnitude < 1e-4 then
					velocity = clipVelocity(velocity, planes[2], 1.0)
				else
					velocity = crease.Unit * crease.Unit:Dot(velocity)
				end
			end
			if velocity:Dot(primal) <= 0 then
				dbg("slideOnce ZERO reversed", "bump=", _bump, "numplanes=", numplanes)
				velocity = Vector3.zero
				break
			end
		end

		dbg(
			"slideOnce bump",
			"bump=",
			_bump,
			"numplanes=",
			numplanes,
			"hitN=",
			hitNormal,
			"velAfter=",
			velocity,
			"spd=",
			velocity.Magnitude
		)
	end

	return velocity, disp, found
end

function WallSlide.resolve(
	self: WallSlide,
	rootPosition: Vector3,
	velocity: Vector3,
	dt: number,
	lastSurfNormal: Vector3?,
	crouchInfo: { rootToTop: number, rootToBottom: number, radius: number, centerOffset: number }
): (Vector3, Vector3, Vector3?, boolean)
	local radius = crouchInfo.radius - 0.05
	local rtb, rtt = crouchInfo.rootToBottom, crouchInfo.rootToTop
	local inVel = velocity -- vitesse d'entree (pour restaurer l'horizontale apres un step-up)

	-- 1. Decoupage en sous-pas pour qu'aucun sweep ne depasse STEP_FACTOR * radius.
	dt = math.min(dt, MAX_DT)

	local maxStep = radius * STEP_FACTOR
	local distFull = velocity.Magnitude * dt
	local nSub = math.ceil(distFull / math.max(maxStep, 1e-3))

	if nSub > MAX_SUBSTEPS then
		-- au-dessus du budget : on limite la distance parcourue ce frame
		-- (leger rubber-band, preferable a un clip a travers le mur)
		nSub = MAX_SUBSTEPS
		dt = nSub * maxStep / math.max(velocity.Magnitude, 1e-3)
	end

	local subDt = dt / math.max(nSub, 1)

	dbg(
		"resolve",
		"spd=",
		velocity.Magnitude,
		"distFull=",
		distFull,
		"nSubNeeded=",
		math.ceil(distFull / math.max(maxStep, 1e-3)),
		"nSubUsed=",
		nSub,
		"clamped=",
		nSub == MAX_SUBSTEPS,
		"subDt=",
		subDt
	)

	local origin = rootPosition
	local totalDisp = Vector3.zero
	local foundNormal: Vector3? = nil
	local surfRef: Vector3? = lastSurfNormal

	for _ = 1, nSub do
		if velocity.Magnitude < 1e-5 then
			break
		end
		local v, disp, n = slideOnce(self, origin, velocity, subDt, radius, rtb, rtt, surfRef)
		velocity = v
		origin += disp
		totalDisp += disp
		if n then
			foundNormal = n
			if n.Y < SURF_THRESHOLD then
				surfRef = n
			end
		end
	end

	-- 2. Snap de surface : recoller la capsule a la rampe courbe.
	--    On sonde DEPUIS L'EXTERIEUR (origin + n*SNAP_OUT) vers la surface : ainsi le cast ne
	--    demarre jamais a l'interieur d'une part (sinon Roblox renvoie nil et on traverse).
	--    Un relevé de jointure (#637) n'est pas recollé de force : le recollage clipperait la vitesse aux plis convexes
	--    (mesuré : 46/52 essais sans accroc au lieu de 51/52 à 150 studs/s) ; l'écart, 0,1 à 0,35 stud, dure un tick.
	if surfRef and velocity:Dot(surfRef) < LEAVE_SPEED then
		local n = surfRef
		local outDist = radius * SNAP_OUT
		local inDist = radius * (SNAP_OUT + SNAP_IN)
		local snapPos = origin + n * outDist
		local hit = hullCast(self, snapPos, radius, rtb, rtt, -n * inDist)
		if hit and hit.Normal.Y < SURF_THRESHOLD then
			-- Le recollage peut lui aussi tomber sur l'arête d'une pièce jointive (#637) : la normale vient alors de la
			-- face lue par un rayon fin (la distance du Blockcast, elle, reste juste).
			local snapN = hit.Normal
			if WallSlide.seamFix and SurfSeam.suspect(snapN, n) then
				local vDir = PhysicsUtils.safeNormalize(PhysicsUtils.projectOnPlane(velocity, n))
				local center = snapPos + Vector3.new(0, (rtt - rtb) * 0.5, 0) - n * hit.Distance
				local faceN = seamFace(self, hit, n, vDir, center, boxReach(n, radius, rtb, rtt), function(f)
					return SurfSeam.faceMatches(f, n)
				end)
				dbg("resolve snap seam", "blockN=", snapN, "faceN=", faceN or "nil")
				if faceN then
					snapN = faceN
				end
			end
			-- shift le long de n pour reposer a SKIN de la surface (recolle des deux cotes)
			local shiftAmt = outDist - hit.Distance + SKIN
			if math.abs(shiftAmt) <= radius * SNAP_MAX then
				local shift = n * shiftAmt
				origin += shift
				totalDisp += shift
				dbg(
					"resolve snap",
					"shiftAmt=",
					shiftAmt,
					"hitN=",
					snapN,
					"velBefore=",
					velocity.Magnitude,
					"velAfter=",
					clipVelocity(velocity, snapN, 1.0).Magnitude
				)
				velocity = clipVelocity(velocity, snapN, 1.0)
				foundNormal = snapN
			end
		end
	end

	-- 3. Step-up aerien : si un rebord QUASI VERTICAL (mur, pas surf) a tue l'horizontale, on
	--    tente de l'enjamber comme au sol au lieu de stopper net le bhop.
	local stepped = false
	local inHoriz = Vector3.new(inVel.X, 0, inVel.Z)
	local outHoriz = Vector3.new(velocity.X, 0, velocity.Z)
	if
		foundNormal
		and foundNormal.Y < Config.SURF_NORMAL_MIN
		and inHoriz.Magnitude > 1e-2
		and outHoriz.Magnitude < inHoriz.Magnitude - 1.0 -- l'horizontale a bien chute
	then
		local stepY = airStepUp(self, origin, inHoriz, radius, rtb, rtt)
		if stepY then
			local shift = Vector3.new(0, stepY, 0)
			origin += shift
			totalDisp += shift
			velocity = Vector3.new(inVel.X, velocity.Y, inVel.Z) -- on enjambe : on garde l'horizontale
			foundNormal = nil -- plus un mur : on a franchi le rebord
			stepped = true
			dbg("airStepUp", "stepY=", stepY, "restoredXZ=", inHoriz.Magnitude)
		end
	end

	return velocity, totalDisp, foundNormal, stepped
end

function WallSlide.commitMove(
	self: WallSlide,
	fromSafe: Vector3,
	candidate: Vector3,
	velocity: Vector3,
	crouchInfo: { rootToTop: number, rootToBottom: number, radius: number },
	surfRef: Vector3?
): (Vector3, Vector3)
	local r = crouchInfo.radius - 0.05
	local rtb, rtt = crouchInfo.rootToBottom, crouchInfo.rootToTop
	local delta = candidate - fromSafe
	if delta.Magnitude < 1e-5 then
		return candidate, velocity
	end
	local dir = delta.Unit

	local hit: RaycastResult? = hullCast(self, fromSafe, r, rtb, rtt, delta)
	-- Jointure de surf (#637) : l'arête d'une pièce jointive de la rampe n'est pas un obstacle. Le candidat vient de
	-- resolve, qui a déjà traité les vrais obstacles : traité comme sans contact (gardé, ou éjecté s'il pénètre).
	if hit and passSeam(self, fromSafe, delta, hit, r, rtb, rtt, surfRef) then
		dbg("commitMove seam", "blockN=", hit.Normal)
		hit = nil
	end
	if not hit then
		-- Le hull n'a rien touche sur tout le trajet → aucun obstacle frontal reel.
		if penInfoRaw(self, candidate, r - 0.05, rtb, rtt) then
			-- Le point final PENETRE une part. Une fois dedans, tous les casts partant de
			-- l'interieur renvoient nil (Roblox) : resolve ne voit plus rien et GroundDetection
			-- ne grounde pas → joueur coince invisible, vitesse gardee mais 0 deplacement.
			-- On EJECTE vers le haut (rampes/sols sont SOUS le joueur) jusqu'a sortir, en gardant
			-- la vitesse. Il ressort SUR la rampe → re-grounde au tick suivant → chemin grounded.
			local pos = candidate
			local freed = false
			for _ = 1, 12 do
				if not penInfoRaw(self, pos, r - 0.05, rtb, rtt) then
					freed = true
					break
				end
				pos += Vector3.new(0, 0.15, 0)
			end
			if not freed then
				pos = fromSafe
			end -- secours : rien de libre vers le haut
			dbg("commitMove penEject", "freed=", freed, "fellBackToSafe=", not freed, "deltaY=", pos.Y - candidate.Y)
			return pos, velocity
		end
		return candidate, velocity
	end

	-- Contact rasant : on longe la surface (dir quasi perpendiculaire a la normale).
	-- Le hull touche deja la rampe → distance ≈ 0, mais ce n'est pas un obstacle frontal.
	-- On garde le candidat tant qu'il ne penetre pas.
	if dir:Dot(hit.Normal) > -0.1 then
		if penInfoRaw(self, candidate, r - 0.05, rtb, rtt) then
			dbg(
				"commitMove grazing PEN",
				"hitN=",
				hit.Normal,
				"dirDotN=",
				dir:Dot(hit.Normal),
				"velBefore=",
				velocity.Magnitude,
				"velAfter=",
				clipVelocity(velocity, hit.Normal, 1.0).Magnitude
			)
			return fromSafe, clipVelocity(velocity, hit.Normal, 1.0)
		end
		return candidate, velocity
	end

	-- Obstruction frontale reelle : clamp + clip.
	local moved = math.max(0, hit.Distance - SKIN)
	local pos = fromSafe + dir * moved
	local vel = velocity
	if velocity:Dot(hit.Normal) < 0 then
		vel = clipVelocity(velocity, hit.Normal, 1.0)
	end
	dbg(
		"commitMove frontal",
		"hitN=",
		hit.Normal,
		"hitDist=",
		hit.Distance,
		"moved=",
		moved,
		"dirDotN=",
		dir:Dot(hit.Normal),
		"velBefore=",
		velocity.Magnitude,
		"velAfter=",
		vel.Magnitude
	)
	return pos, vel
end

-- Apres un step-up aerien, on ne passe PAS par commitMove (son sweep diagonal depuis fromSafe
-- raccrocherait encore le rebord enjambe). On garde le candidat sureleve (deja verifie sans
-- collision par airStepUp) et on applique seulement la securite anti-penetration : si le point
-- penetre une part, on ejecte vers le haut ; en dernier recours on retombe sur fromSafe.
function WallSlide.ejectUp(
	self: WallSlide,
	candidate: Vector3,
	fromSafe: Vector3,
	crouchInfo: { rootToTop: number, rootToBottom: number, radius: number }
): Vector3
	local r = crouchInfo.radius - 0.05
	local rtb, rtt = crouchInfo.rootToBottom, crouchInfo.rootToTop
	if not penInfoRaw(self, candidate, r - 0.05, rtb, rtt) then
		return candidate
	end
	local pos = candidate
	for _ = 1, 12 do
		if not penInfoRaw(self, pos, r - 0.05, rtb, rtt) then
			return pos
		end
		pos += Vector3.new(0, 0.15, 0)
	end
	return fromSafe
end

return WallSlide
