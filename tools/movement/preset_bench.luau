--!nocheck
-- Mesures hors jeu des préréglages de mouvement (#643) : préréglage Actuel contre Source, à 64 Hz (tick du jeu) et
-- 128 Hz (serveurs de surf, mesure seulement). Lancer depuis la racine du worktree :
--   lune run tools/movement/preset_bench.luau
-- Physique pure du jeu (PhysicsStepAir, PhysicsStepGround, PhysicsUtils, valeurs de MovementConfig réécrites par
-- MovementPresets.apply), rejouée dans l'ordre des ticks de CharacterMotor en vol libre (sans collision : sol plat en
-- y = 0, rampe = plan infini). Les mesures sur la vraie map (Huit, rampe réelle) sont dans tools/map/huit_probe.luau.
-- Colonne « CS:GO » : même calcul dans l'ordre de gamemovement.cpp (Source SDK 2013) avec les cvars CS:GO, comme repère.

local Vector3 = require("@lune/roblox").Vector3
local Loader = require("../../tests/lib/Loader")

local loader = Loader.new()
local Config = loader:require("src/shared/MovementConfig")
local Presets = loader:require("src/shared/MovementPresets")
local Air = loader:require("src/shared/movement/PhysicsStepAir")
local Utils = loader:require("src/shared/PhysicsUtils")

local Bench = {}

-- Cette méthode permet de donner la direction d'air strafe optimale lorsque l'accélération d'un tick dépasse le
-- plafond (toujours le cas ici) : horizontale, perpendiculaire à la vitesse horizontale.
local function perpendicular(v: Vector3): Vector3
	local h = Vector3.new(v.X, 0, v.Z)
	if h.Magnitude < 1e-6 then
		return Vector3.xAxis
	end
	return Vector3.new(-h.Z, 0, h.X).Unit
end

-- Cette méthode permet de mesurer la vitesse horizontale après `seconds` d'air strafe parfait depuis `v0` (studs/s),
-- au tick `hz`, avec le préréglage courant (pas de gravité : elle ne change rien à l'horizontale).
function Bench.strafe(v0: number, seconds: number, hz: number): number
	local dt = 1 / hz
	local v = Vector3.new(v0, 0, 0)
	for _ = 1, math.floor(seconds * hz + 0.5) do
		v = Air.step(v, perpendicular(v), Config.RUN_SPEED, 1, dt)
	end
	return Vector3.new(v.X, 0, v.Z).Magnitude
end

-- Cette méthode permet de jouer un saut sur sol plat dans l'ordre de CharacterMotor (tick du saut au sol, puis ticks
-- en l'air : demi-pas de gravité, déplacement, demi-pas, chute plafonnée) ; renvoie hauteur (studs), durée en l'air
-- (s) et distance (studs) à vitesse horizontale `vx` sans appui.
function Bench.jump(vx: number, hz: number): (number, number, number)
	local dt = 1 / hz
	local y, x = 0, vx * dt -- tick du saut : déplacement au sol
	local vy = Config.JUMP_VELOCITY + Config.GRAVITY * dt * Config.JUMP_TICK_GRAVITY
	local top, ticks = 0, 1
	repeat
		vy += Config.GRAVITY * 0.5 * dt
		y += vy * dt
		x += vx * dt
		vy = math.max(vy + Config.GRAVITY * 0.5 * dt, -Config.MAX_FALL_SPEED)
		top = math.max(top, y)
		ticks += 1
	until y <= 0
	return top, ticks * dt, x
end

-- Cette méthode permet de jouer le même saut dans l'ordre de gamemovement.cpp avec les cvars CS:GO (repère) :
-- StartGravity, saut et FinishGravity (CheckJumpButton), AirMove, FinishGravity ; unités Source rendues en studs.
function Bench.jumpSource(vx: number, hz: number): (number, number, number)
	local s, dt = Presets.SCALE, 1 / hz
	local g, j = 800, 301.993377
	local y, x, vy = 0, 0, 0
	vy = vy - g * 0.5 * dt + j - g * 0.5 * dt -- StartGravity, impulsion, FinishGravity du saut
	local top, ticks = 0, 0
	repeat
		y += vy * dt -- AirMove / TryPlayerMove
		x += vx / s * dt
		vy -= g * 0.5 * dt -- FinishGravity
		top = math.max(top, y)
		ticks += 1
		vy -= g * 0.5 * dt -- StartGravity du tick suivant
	until y <= 0
	return top * s, ticks * dt, x * s
end

-- Cette méthode permet d'enchaîner `hops` bhops parfaits (auto-bhop, air strafe perpendiculaire en l'air, un tick au
-- sol par rebond avec accélération au sol sans friction comme CharacterMotor) depuis `v0` ; renvoie la vitesse
-- horizontale finale et la distance parcourue.
function Bench.bhop(v0: number, hops: number, hz: number): (number, number)
	local dt = 1 / hz
	local v = Vector3.new(v0, 0, 0)
	local dist = 0
	for _ = 1, hops do
		-- tick au sol : accélération sans friction (BhopSystem.skipFriction), saut
		local h = Utils.accelerate(Vector3.new(v.X, 0, v.Z), perpendicular(v), Config.RUN_SPEED, Config.GROUND_ACCEL, dt)
		dist += h.Magnitude * dt
		local vy = Config.JUMP_VELOCITY + Config.GRAVITY * dt * Config.JUMP_TICK_GRAVITY
		v = Vector3.new(h.X, vy, h.Z)
		local y = 0
		repeat
			local friction = Air.surfaceFriction(v.Y, false) -- montée lente : 0,25 en Source (CharacterMotor)
			v += Vector3.new(0, Config.GRAVITY * 0.5 * dt, 0)
			v = Air.step(v, perpendicular(v), Config.RUN_SPEED, friction, dt)
			y += v.Y * dt
			dist += Vector3.new(v.X, 0, v.Z).Magnitude * dt
			v += Vector3.new(0, Config.GRAVITY * 0.5 * dt, 0)
			v = Vector3.new(v.X, math.max(v.Y, -Config.MAX_FALL_SPEED), v.Z)
		until y <= 0
		v = Utils.clampHorizontal(v, Config.MAX_HORIZONTAL_SPEED)
	end
	return Vector3.new(v.X, 0, v.Z).Magnitude, dist
end

-- Cette méthode permet de mesurer la vitesse gagnée en tombant de `height` studs sur une rampe plane à `angle` degrés
-- (plan infini), arrivée à vitesse horizontale `vx` le long de la rampe, puis `slide` s sans appui sur elle : chute
-- plafonnée hors surf, ClipVelocity au contact (overbounce 1), gravité en leapfrog et clip à chaque tick ensuite.
-- Renvoie la vitesse 3D au contact (après clip) et après la glissade.
function Bench.rampDrop(height: number, angle: number, vx: number, slide: number, hz: number): (number, number)
	local dt = 1 / hz
	local a = math.rad(angle)
	local n = Vector3.new(0, math.cos(a), math.sin(a)) -- rampe qui descend vers -Z, passe par l'origine
	local p = Vector3.new(0, height, 0)
	local v = Vector3.new(vx, 0, 0)
	local surf = false
	local atContact, t = nil, 0
	while true do
		v += Vector3.new(0, Config.GRAVITY * 0.5 * dt, 0)
		p += v * dt
		local depth = p:Dot(n)
		if depth < 0 then -- traversée : remise sur le plan, vitesse clippée
			p -= n * depth
			v = v - n * math.min(v:Dot(n), 0)
			surf = true
		end
		v += Vector3.new(0, Config.GRAVITY * 0.5 * dt, 0)
		if surf then
			v = v - n * math.min(v:Dot(n), 0) -- maintien au contact (sonde de WallSlide)
		elseif v.Y < -Config.MAX_FALL_SPEED then
			v = Vector3.new(v.X, -Config.MAX_FALL_SPEED, v.Z)
		end
		v = Utils.clampHorizontal(v, Config.MAX_HORIZONTAL_SPEED, surf)
		if surf then
			atContact = atContact or v.Magnitude
			t += dt
			if t >= slide then
				break
			end
		end
	end
	return atContact, v.Magnitude
end

-- Cette méthode permet d'écrire le tableau des mesures pour les deux préréglages.
local function report()
	local lines = {}
	-- Cette méthode permet d'ajouter une ligne du tableau, une colonne par préréglage joué tour à tour.
	local function row(label, fmt, fn)
		local cols = {}
		for _, name in Presets.NAMES do
			Presets.apply(name)
			table.insert(cols, string.format(fmt, fn()))
		end
		Presets.apply(Presets.DEFAULT)
		table.insert(lines, string.format("| %s | %s |", label, table.concat(cols, " | ")))
	end
	table.insert(lines, "| Mesure | " .. table.concat(Presets.NAMES, " | ") .. " |")
	table.insert(lines, "|---|" .. string.rep("---|", #Presets.NAMES))
	for _, hz in { 64, 128 } do
		for _, v0 in { 30, 100, 250 } do
			row(string.format("Air strafe 1 s depuis %d studs/s, %d Hz (studs/s)", v0, hz), "%.1f", function()
				return Bench.strafe(v0, 1, hz)
			end)
		end
	end
	row("Saut sur place, 64 Hz : hauteur (studs)", "%.2f", function()
		return (Bench.jump(0, 64))
	end)
	row("Saut sur place, 128 Hz : hauteur (studs)", "%.2f", function()
		return (Bench.jump(0, 128))
	end)
	row("Saut à 30 studs/s, 64 Hz : durée (s) / distance (studs)", "%s", function()
		local _, air, dist = Bench.jump(30, 64)
		return string.format("%.3f / %.1f", air, dist)
	end)
	row("10 bhops parfaits depuis 30 studs/s, 64 Hz : vitesse / distance", "%s", function()
		local v, d = Bench.bhop(30, 10, 64)
		return string.format("%.0f / %.0f", v, d)
	end)
	for _, h in { 20, 60, 150 } do
		row(string.format("Chute de %d studs sur rampe 57°, à 100 studs/s : contact / après 1 s", h), "%s", function()
			local c, after = Bench.rampDrop(h, 57, 100, 1, 64)
			return string.format("%.0f / %.0f", c, after)
		end)
	end
	local sh, sa, sd = Bench.jumpSource(30, 64)
	local sh128 = Bench.jumpSource(0, 128)
	table.insert(
		lines,
		string.format(
			"\nRepère CS:GO (ordre de gamemovement.cpp) : saut %.2f studs (%.2f u) à 64 Hz, %.2f studs (%.2f u) à 128 Hz ; à 30 studs/s %.3f s / %.1f studs",
			sh,
			sh / Presets.SCALE,
			sh128,
			sh128 / Presets.SCALE,
			sa,
			sd
		)
	)
	return table.concat(lines, "\n")
end

print(report())

return Bench
