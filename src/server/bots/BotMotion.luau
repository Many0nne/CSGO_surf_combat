-- Mouvement d'un bot côté serveur (#139) : même physique que le joueur (CharacterMotor), en ticks fixes de 64 Hz
-- (StepTiming), animations 3e personne jouées sur son Animator (répliquées par Roblox), position publiée aux clients à
-- la cadence réseau d'un joueur (CharacterSync.relayBot) pour être interpolée comme la sienne.
-- L'intention (direction, saut, grimpe, bhop) vient du suivi de chemin (BotNavigator, #140, #151), le regard imposé
-- (cible, angle tenu) du comportement (BotBrain, #141) ; sur une échelle,
-- la vitesse est celle du joueur (LadderRules), en poussant vers le mur ; en bhop, air strafe (BotRules).
-- Rampe de surf (#142) : le trajet de l'arête, simulé au démarrage par le plan (RampSim), est rejoué tel quel (le surf
-- n'est pas simulé par bot), l'écart de départ résorbé en RAMP_BLEND_TIME ; regard et animations continuent.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotConfig = require(ReplicatedStorage.Shared.BotConfig)
local BotRules = require(ReplicatedStorage.Shared.BotRules)
local CharacterAnimator = require(ReplicatedStorage.Shared.CharacterAnimator)
local CharacterMotor = require(ReplicatedStorage.Shared.movement.CharacterMotor)
local LadderRules = require(ReplicatedStorage.Shared.LadderRules)
local Config = require(ReplicatedStorage.Shared.MovementConfig)
local PhysicsUtils = require(ReplicatedStorage.Shared.PhysicsUtils)
local RampRules = require(ReplicatedStorage.Shared.RampRules)
local StepTiming = require(ReplicatedStorage.Shared.StepTiming)
local WeaponConfig = require(ReplicatedStorage.Shared.WeaponConfig)
local BotNavigator = require(script.Parent.BotNavigator)
local NavPlan = require(script.Parent.NavPlan)

local BotMotion = {}
BotMotion.__index = BotMotion

type Relay = (Model, BasePart, CFrame) -> ()

-- Regard imposé par le comportement (BotBrain, #141) : point regardé (cible en combat, angle tenu), nil pour regarder
-- où il va ; aiming : il vise une cible (rotation rapide, et pas de gain d'air strafe pendant la visée)
export type Gaze = { lookAt: Vector3?, aiming: boolean }

-- Attribut de la racine pendant un trajet rejoué : nom du circuit (#696), sinon "rampe" (mesures, debug)
local RIDE_ATTRIBUTE = "NavRide"

-- Trajet de rampe rejoué : temps écoulé, écart entre le bot et le départ du trajet
type Ride = { traj: RampRules.Trajectory, tick: number, offset: Vector3 } -- tick : pas du trajet rejoués

export type BotMotion = typeof(setmetatable(
	{} :: {
		char: Model,
		root: BasePart,
		motor: CharacterMotor.CharacterMotor,
		animator: any,
		relay: Relay,
		rng: Random,
		navigator: BotNavigator.BotNavigator,
		yaw: number,
		tickAccumulator: number,
		frozen: boolean,
		wishSpeed: number,
		gaze: Gaze,
		ride: Ride?, -- trajet de rampe en cours (#142)
		lastRide: string?, -- dernier trajet joué (nom du circuit, sinon "rampe") et instant de sa fin (os.clock, bilan #696)
		lastRideEnd: number,
		-- Direction de marche imposée (sortie de la prison ouverte, #743) : remplace celle du chemin, sans saut
		exitWish: Vector3?,
	},
	BotMotion
))

-- Cette méthode permet de lire la vitesse de course d'un bot selon l'arme qu'il tient lorsqu'il apparaît (comme
-- WeaponSystem pour le joueur : RUN_SPEED × RunSpeedMultiplier de l'arme).
local function runSpeedFor(weaponName: string?): number
	local cfg = weaponName and WeaponConfig.Weapons[weaponName]
	local multiplier = if cfg and type(cfg.RunSpeedMultiplier) == "number" then cfg.RunSpeedMultiplier else 1
	return Config.RUN_SPEED * multiplier
end

-- Cette méthode permet de démarrer le mouvement d'un bot lorsqu'il apparaît ; weaponName est l'arme qu'il tient.
function BotMotion.new(char: Model, root: BasePart, humanoid: Humanoid, weaponName: string?, relay: Relay): BotMotion
	local rng = Random.new()
	local runSpeed = runSpeedFor(weaponName)
	local self = setmetatable({
		char = char,
		root = root,
		motor = CharacterMotor.new(char, root, false),
		animator = CharacterAnimator.new(humanoid),
		relay = relay,
		rng = rng,
		navigator = BotNavigator.new(rng, runSpeed),
		yaw = rng:NextNumber(0, 360),
		tickAccumulator = 0,
		frozen = false,
		wishSpeed = runSpeed,
		gaze = { lookAt = nil, aiming = false },
		lastRideEnd = -math.huge,
	}, BotMotion)
	return self
end

-- Cette méthode permet de régler la vitesse de course lorsque le bot change d'arme (couteau plus rapide que l'AWP).
function BotMotion.setWeapon(self: BotMotion, weaponName: string?)
	local runSpeed = runSpeedFor(weaponName)
	self.wishSpeed = runSpeed
	self.navigator.runSpeed = runSpeed
end

-- Cette méthode permet de figer ou relâcher un bot lorsqu'un outil de debug le demande : figé, il ne veut plus avancer
-- ni sauter, mais la gravité et les collisions continuent.
function BotMotion.setFrozen(self: BotMotion, frozen: boolean)
	self.frozen = frozen
end

-- Cette méthode permet de replacer le bot lorsque le serveur le téléporte (prison, #743) : trajet de rampe abandonné,
-- vitesse nulle, chemin recalculé depuis l'arrivée, sortie imposée oubliée.
function BotMotion.teleport(self: BotMotion, cf: CFrame)
	self.ride = nil
	self.root:SetAttribute(RIDE_ATTRIBUTE, nil)
	self.exitWish = nil
	self.motor.velocity = Vector3.zero
	self.motor:teleport(cf)
	self.navigator:_dropPath()
end

-- Cette méthode permet d'imposer une direction de marche (horizontale) au bot, ou de le rendre à son chemin (nil),
-- lorsque la prison s'ouvre ou qu'il en est sorti (#743).
function BotMotion.setExitWish(self: BotMotion, direction: Vector3?)
	self.exitWish = if direction then Vector3.new(direction.X, 0, direction.Z).Unit else nil
end

-- Cette méthode permet de tourner le regard du bot lorsqu'un tick est joué : vers le point imposé par le comportement
-- (cible, angle tenu), sinon vers la direction donnée ; renvoie l'orientation de la racine.
function BotMotion._turn(self: BotMotion, pos: Vector3, direction: Vector3, dt: number): CFrame
	local gaze = self.gaze
	local lookAt = gaze.lookAt
	local wantedYaw = if lookAt then BotRules.yawOf(lookAt - pos) else BotRules.yawOf(direction)
	if wantedYaw then
		local rate = if gaze.aiming and lookAt then BotConfig.COMBAT_TURN_RATE else BotConfig.NAV_TURN_RATE
		self.yaw = BotRules.turnToward(self.yaw, wantedYaw, rate, dt)
	end
	return BotRules.headingRotation(self.yaw)
end

-- Cette méthode permet de jouer un tick du trajet de rampe lorsque le bot surfe (#142), même figé (comme la gravité) :
-- position et vitesse lues dans le trajet ; à la fin, posé sur la case de sortie, le suivi de chemin reprend.
function BotMotion._rideTick(self: BotMotion, dt: number)
	local ride = self.ride :: Ride
	ride.tick += 1
	local t = ride.tick * ride.traj.dt
	local motor = self.motor
	local ci = motor:standInfo()
	local foot, velocity, state = RampRules.sample(ride.traj, t)
	local pos = foot + RampRules.blend(ride.offset, t) + Vector3.new(0, ci.rootToBottom, 0)
	local rotation = self:_turn(pos, velocity, dt)
	local cf = CFrame.new(pos) * rotation
	if ride.tick >= #ride.traj.points - 1 then
		local flat = Vector3.new(velocity.X, 0, velocity.Z)
		if ride.traj.circuit and flat.Magnitude > self.wishSpeed then
			-- Circuit enregistré (#696) : le joueur se posait parfois vite ; le bot repart à sa vitesse de course plutôt
			-- que de glisser au-delà d'une plateforme étroite
			flat = flat.Unit * self.wishSpeed
		end
		motor.velocity = flat
		motor:teleport(cf)
		self.ride = nil
		self.lastRide, self.lastRideEnd = ride.traj.circuit or "rampe", os.clock()
		self.root:SetAttribute(RIDE_ATTRIBUTE, nil)
		self.navigator:rideFinished(ride.traj)
	else
		motor.velocity = velocity
		motor:_place(cf)
	end
	self.animator:update({
		onGround = state == RampRules.GROUND,
		crouching = false,
		surfing = state == RampRules.SURF,
		speed = PhysicsUtils.getXZ(velocity).Magnitude,
		verticalSpeed = velocity.Y,
	})
end

-- Cette méthode permet d'avancer le bot d'un tick fixe lorsque la boucle serveur en joue un : intention du suivi de
-- chemin, échelle si le bot est dans son volume, puis le même pas que le joueur (sol, transitions, physique,
-- collisions), puis le regard et l'animation.
function BotMotion._tick(self: BotMotion, dt: number)
	if self.ride then
		self:_rideTick(dt)
		return
	end
	local motor = self.motor
	local gnd = motor:beginTick(dt)
	local _, isGroundedState, isAirborneState = motor:updateState(gnd, false)
	local ci = motor:standInfo()
	local pos = motor.cframe.Position
	local foot = pos - Vector3.new(0, ci.rootToBottom, 0)
	local speedBefore = PhysicsUtils.getXZ(motor.velocity).Magnitude

	local intent = self.navigator:update(NavPlan.get(), foot, isGroundedState, speedBefore, motor.velocity.Y, dt)
	local frozen = self.frozen
	local exitWish = self.exitWish
	if intent.ride and not frozen and not exitWish then
		-- Rampe (#142) : le trajet commence à la case d'entrée, l'écart avec le bot se résorbe au départ
		self.ride = { traj = intent.ride, tick = 0, offset = foot - intent.ride.points[1] }
		self.root:SetAttribute(RIDE_ATTRIBUTE, intent.ride.circuit or "rampe")
		self:_rideTick(dt)
		return
	end
	-- Sortie de prison (#743) : tout droit vers la face ouverte, sans saut ni échelle ni bhop
	local wishdir = if frozen then Vector3.zero elseif exitWish then exitWish else intent.wishdir
	local wishspeed = if frozen or wishdir.Magnitude < 1e-3 then 0 else self.wishSpeed
	local jump = not frozen and not exitWish and intent.jump

	-- Échelle (comme MovementController) : pousser vers le mur fait monter ; ni friction, ni gravité, ni saut normal
	local onLadder = false
	local plan = NavPlan.get()
	if not frozen and not exitWish and intent.climb and plan then
		local normal = NavPlan.ladderAt(plan, pos)
		if normal then
			motor.velocity = LadderRules.climbVelocity(-normal, normal, Config.LADDER_CLIMB_SPEED, gnd.onGround)
			motor:setAirborne()
			onLadder, isGroundedState, isAirborneState = true, false, true
			wishdir = -normal
		end
	end

	local bhop = not frozen and not exitWish and intent.bhop
	local gaze = self.gaze
	local aiming = gaze.aiming and gaze.lookAt ~= nil
	local willJump = false
	local recovering = false
	if isGroundedState then
		-- Bhop (#151) : ressaut à l'atterrissage sans friction, la vitesse gagnée en l'air est gardée
		willJump = motor:groundPhysics(gnd, wishdir, wishspeed, dt, jump, bhop and jump, false)
	elseif isAirborneState and not onLadder then
		local surfNormal = motor.surfNormal
		if not frozen and BotConfig.RAMP_RECOVER and surfNormal then
			-- Tombé sur une rampe hors trajet (#595) : il surfe (appui vers la rampe, le long de sa vitesse ou vers la
			-- sortie la plus proche) au lieu de glisser au fond ; le chemin reprend où il atterrit
			local _, tangent = RampRules.recoveryWish(surfNormal, 1)
			if tangent then
				local fallback = if plan then RampRules.exitSign(pos, tangent, NavPlan.ladderFeet(plan)) else nil
				local sign = RampRules.recoverySign(motor.velocity, tangent, fallback)
				wishdir = RampRules.recoveryWish(surfNormal, sign)
				wishspeed = self.wishSpeed
				recovering = true
			end
		elseif bhop and not aiming then
			-- Air strafe vers le cap visé : gain sous la vitesse visée, freinage au-dessus, sinon plane ou tourne
			wishdir, wishspeed =
				BotRules.airStrafe(motor.velocity, wishdir, intent.targetSpeed, wishspeed, dt, intent.strafeNoise)
		elseif bhop then
			-- En bhop pendant une visée (#141) : comme un joueur qui arrête de strafer pour tirer, il ne gagne rien,
			-- mais il garde son cap (#595 : sans air control, il filait tout droit et tombait du quai)
			wishdir, wishspeed = BotRules.aimingAirStrafe(motor.velocity, wishdir, wishspeed, dt)
		elseif not intent.airControl then
			-- Hors bhop, pas d'air strafe (seuls un saut ou une descente visent leur case)
			wishdir = Vector3.zero
		end
		motor:airPhysics(wishdir, wishspeed, dt, false)
	end

	-- Regard : vers le point imposé par le comportement (cible, angle tenu) ; sinon en bhop ou en surf il suit la
	-- vitesse (comme la caméra d'un joueur qui strafe), sinon la direction voulue
	local rotation = self:_turn(pos, if bhop or recovering then motor.velocity else wishdir, dt)
	motor:move(gnd, dt, ci, rotation, isGroundedState, isAirborneState, willJump, onLadder)

	local speed = PhysicsUtils.getXZ(motor.velocity).Magnitude
	self.animator:update({
		onGround = isGroundedState,
		crouching = false,
		surfing = isAirborneState and motor.surfNormal ~= nil,
		speed = speed,
		verticalSpeed = motor.velocity.Y,
	})
	motor:endTick(isGroundedState)
end

-- Cette méthode permet d'avancer le bot du temps serveur écoulé (dt) lorsque Heartbeat passe : ticks fixes joués. La
-- position est publiée à part (publish), à la cadence réseau commune à tous les bots (BotManager, #607).
function BotMotion.update(self: BotMotion, dt: number)
	local ticks
	ticks, self.tickAccumulator = StepTiming.advance(self.tickAccumulator, dt)
	for _ = 1, ticks do
		self:_tick(StepTiming.TICK)
	end
end

-- Cette méthode permet de publier la position du bot (racine serveur, relais aux clients) lorsque la cadence réseau
-- des bots est atteinte (NET_SYNC_RATE, même frame pour tous : un seul paquet groupé, #607).
function BotMotion.publish(self: BotMotion)
	self.relay(self.char, self.root, self.motor.cframe)
end

-- Cette méthode permet de lire la position simulée du bot lorsqu'un outil de debug ou la population la demande.
function BotMotion.position(self: BotMotion): Vector3
	return self.motor.cframe.Position
end

return BotMotion
