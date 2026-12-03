--!nocheck
-- Mesures de surf sur le Col (#646, docs/maps.md « Le Col ») : le mouvement du jeu (CharacterMotor, ticks de 64 Hz,
-- boosts comme BoostSystem) piloté par un surfeur automatique, sur une copie de la map rangée dans un WorldModel
-- (même méthode que huit_probe.luau). À coller dans execute_luau (MCP Studio, mode Edit, plugin Rojo connecté au
-- worktree), sans la dernière ligne (`return Probe`), suivi d'un appel lancé en tâche, résultat lu dans le journal
-- (LogService) ou get_console_output (CLAUDE.md « Appels MCP courts ») :
--   task.spawn(function() print(Probe.swing(-1, 1, 20)) end)  -- va-et-vient dans le U nord (face intérieure), 20 s
--   task.spawn(function() print(Probe.freePath(250)) end)     -- accrocs : 2 U × 2 faces × 20 points
--   task.spawn(function() print(Probe.launchers()) end)       -- où arrive chaque lanceur
--   task.spawn(function() print(Probe.decks()) end)           -- où tombe-t-on en sortant des sommets
-- Rien n'est laissé dans la place : la copie est détruite à la fin de chaque mesure.

local RS = game:GetService("ReplicatedStorage")
-- modules chargés depuis une copie fraîche de Shared : le cache de require de Studio garde sinon la version d'un
-- appel précédent, même après une synchro Rojo (piège de #637 ; ici MapRules d'avant #642 : le portique ajoutait 120
-- studs/s au lieu de viser sa cible). La copie est retirée dès les modules chargés.
local sharedCopy = RS.Shared:Clone()
sharedCopy.Name = "ColProbeShared"
sharedCopy.Parent = game:GetService("ServerStorage")
local CharacterMotor = require(sharedCopy.movement.CharacterMotor)
local Config = require(sharedCopy.MovementConfig)
local MapRules = require(sharedCopy.MapRules)
local PhysicsUtils = require(sharedCopy.PhysicsUtils)
local StepTiming = require(sharedCopy.StepTiming)
sharedCopy:Destroy()
local RampSim = require(game:GetService("ServerScriptService").Server.bots.RampSim)

local Probe = {}
local DT = StepTiming.TICK
local NAME = "Col"
-- cotes du plan lues sur la map (attributs posés par build_col.luau) : la sonde suit le générateur
local PLAN = workspace.Maps:FindFirstChild(NAME)
assert(PLAN and PLAN:GetAttribute("UHalf"), "map Col absente ou sans ses cotes (régénérer avec build_col.luau)")
local OFFSET = PLAN:GetAttribute("Offset")
local U_Z, U_HALF = PLAN:GetAttribute("UZ"), PLAN:GetAttribute("UHalf")
local U_BOTTOM, U_RIM = PLAN:GetAttribute("UBottom"), PLAN:GetAttribute("URim")
local ANGLE = math.rad(PLAN:GetAttribute("RidgeAngle"))
local DECK_X, DECK_Z, DECK_TOP = PLAN:GetAttribute("DeckX"), PLAN:GetAttribute("DeckZ"), PLAN:GetAttribute("DeckTop")

-- Cette méthode permet de donner la hauteur de crête d'un U à l'abscisse x.
local function crestY(x)
	local t = math.clamp(x / U_HALF, -1, 1)
	return U_BOTTOM + (U_RIM - U_BOTTOM) * t * t
end

-- Cette méthode permet de copier la map dans un WorldModel hors du Workspace ; renvoie le monde, la map et ses boosts.
local function world()
	local src = workspace.Maps:FindFirstChild(NAME)
	assert(src, "map absente de Workspace.Maps : " .. NAME)
	for _, old in game:GetService("ServerStorage"):GetChildren() do
		if old.Name == "ColProbeWorld" then
			old:Destroy()
		end
	end
	local wm = Instance.new("WorldModel")
	wm.Name = "ColProbeWorld"
	wm.Parent = game:GetService("ServerStorage")
	local map = src:Clone()
	map.Parent = wm
	local boosts = {}
	for _, b in map.Boosts:GetChildren() do
		local kind = b:GetAttribute("Kind")
		table.insert(boosts, { part = b, kind = kind, cooldown = MapRules.DEFAULT_COOLDOWN[kind] or 1, last = -1e9 })
	end
	return wm, map, boosts
end

-- Cette méthode permet de créer un surfeur simulé dans un monde, à une position et une vitesse données.
local function surfer(wm, pos, vel, airborne)
	local rig = RampSim.newRig()
	rig.root.CFrame = CFrame.new(pos)
	rig.body.CFrame = CFrame.new(pos)
	local motor = CharacterMotor.new(rig.model, rig.root, false, wm)
	motor:teleport(CFrame.new(pos))
	motor.velocity = vel
	if airborne then
		motor:setAirborne()
	end
	return { motor = motor, ci = motor:standInfo(), time = 0 }
end

-- Cette méthode permet de jouer un tick du mouvement avec l'intention de `ctrl`, puis les boosts ; renvoie le boost
-- déclenché et l'état au sol.
local function tick(st, ctrl, boosts)
	local m = st.motor
	local gnd = m:beginTick(DT)
	local _, grounded, airborne = m:updateState(gnd, false)
	local wish, speed = ctrl(st, grounded)
	if grounded then
		m:groundPhysics(gnd, wish, speed, DT, false, false, false)
	elseif airborne then
		m:airPhysics(wish, speed, DT, false)
	end
	m:move(gnd, DT, st.ci, CFrame.new(), grounded, airborne, false, false)
	st.time += DT
	local fired = nil
	local pos = m.cframe.Position
	for _, b in boosts do
		if
			MapRules.contains(b.part.CFrame, b.part.Size, pos, Config.CHAR_RADIUS)
			and st.time - b.last >= b.cooldown
		then
			local nv = MapRules.velocityAfter(
				b.kind,
				m.velocity,
				b.part:GetAttribute("Velocity"),
				b.part:GetAttribute("TargetSpeed"),
				b.part.CFrame.LookVector,
				Config.MAX_HORIZONTAL_SPEED
			)
			if nv then
				b.last = st.time
				local before = m.velocity
				m.velocity = PhysicsUtils.clampHorizontal(nv, Config.MAX_HORIZONTAL_SPEED)
				if b.kind ~= "Portal" then
					m:setAirborne()
				end
				fired = { name = b.part.Name, before = before }
			end
		end
	end
	m:endTick(grounded)
	return fired, grounded
end

-- Cette méthode permet de donner la vitesse horizontale (compteur).
local function hspeed(st)
	local v = st.motor.velocity
	return math.sqrt(v.X * v.X + v.Z * v.Z)
end

-- Cette méthode permet de piloter un surfeur qui tient sa hauteur lorsqu'il est plus de `depth` studs sous la crête :
-- appui vers la rampe en travers du U seulement (l'appui le long de la normale le retenait en amont).
local function holder(depth)
	return function(st, grounded)
		local m = st.motor
		if grounded then
			return Vector3.zero, 0
		end
		local n = m.surfNormal
		local pos = m.cframe.Position
		if n and crestY(pos.X - OFFSET.X) + OFFSET.Y - pos.Y > depth then
			return Vector3.new(0, 0, -math.sign(n.Z)), Config.RUN_SPEED
		end
		return Vector3.zero, 0
	end
end

-- Cette méthode permet de poser un surfeur collé à une face d'un U (zs = -1 nord, 1 sud ; inner = face tournée vers la
-- cour) à l'abscisse x, `down` studs sous la crête, avec la vitesse horizontale vx le long du U.
local function placed(wm, zs, inner, x, down, vx)
	local side = Vector3.new(0, 0, if inner then -zs else zs)
	local c = OFFSET + Vector3.new(x, crestY(x), zs * U_Z)
	local onFace = c + side * (down * math.cos(ANGLE)) - Vector3.new(0, down * math.sin(ANGLE), 0)
	local ray = wm:Raycast(onFace + side * 5 + Vector3.new(0, 5, 0), -(side * 5 + Vector3.new(0, 5, 0)) * 2)
	if not ray then
		return nil
	end
	local nn = ray.Normal
	local sup = 0.95 * (math.abs(nn.X) + math.abs(nn.Z)) + 2.4 * math.abs(nn.Y)
	local along = Vector3.new(1, 0, 0)
	local dir = (along - nn * along:Dot(nn)).Unit
	return surfer(wm, ray.Position + nn * (sup + 0.02), dir * vx, true)
end

-- Cette méthode permet de mesurer un va-et-vient : surfeur lâché sans vitesse sur la face d'un U (zs), près du bord
-- ouest (x -260), qui tient sa hauteur ; relève la vitesse à chaque passage au fond, le point haut de chaque demi-tour,
-- les sorties de rampe et la fin (chute, sortie par un bout).
function Probe.swing(zs, innerFlag, seconds)
	local wm, _, boosts = world()
	local inner = innerFlag ~= 0
	local st = placed(wm, zs, inner, -260, 10, 0)
	if not st then
		wm:Destroy()
		return "pose impossible : aucun rayon ne touche la face (cotes de la map changées ?)"
	end
	local hold = holder(10)
	local lines = {
		string.format(
			"%s : va-et-vient, U %s, face %s",
			NAME,
			if zs < 0 then "nord" else "sud",
			if inner then "int" else "ext"
		),
	}
	local peak, passes, air, turned = -math.huge, 0, 0, false
	local lastX = st.motor.cframe.Position.X - OFFSET.X
	for _ = 1, math.floor(64 * (seconds or 20)) do
		local fired = tick(st, hold, boosts)
		local pos = st.motor.cframe.Position
		local x = pos.X - OFFSET.X
		peak = math.max(peak, pos.Y)
		if fired then
			local b = fired.before
			table.insert(
				lines,
				string.format(
					"  %5.2f s %s : %.0f → %.0f studs/s",
					st.time,
					fired.name,
					Vector3.new(b.X, 0, b.Z).Magnitude,
					hspeed(st)
				)
			)
		end
		if (lastX < 0) ~= (x < 0) then
			passes += 1
			turned = false
			table.insert(
				lines,
				string.format("  %5.2f s fond (passage %d) : %.0f studs/s", st.time, passes, hspeed(st))
			)
		end
		if not turned and passes > 0 and math.abs(st.motor.velocity.X) < 3 then
			turned = true
			table.insert(
				lines,
				string.format(
					"  %5.2f s demi-tour côté %s à y %.0f",
					st.time,
					if x < 0 then "ouest" else "est",
					peak
				)
			)
			peak = -math.huge
		end
		if st.motor.surfNormal then
			air = 0
		else
			air += 1
			if air == 7 then
				table.insert(lines, string.format("  %5.2f s quitte la rampe en x %.0f, y %.0f", st.time, x, pos.Y))
			end
		end
		lastX = x
		if pos.Y < 40 then
			table.insert(lines, string.format("  CHUTE à %.2f s (x %.0f)", st.time, x))
			break
		end
		if math.abs(x) > U_HALF + 30 then
			table.insert(lines, string.format("  SORTIE par le bout à %.2f s (x %.0f, y %.0f)", st.time, x, pos.Y))
			break
		end
	end
	table.insert(lines, string.format("  fin à %.1f s, %d passages au fond", st.time, passes))
	wm:Destroy()
	return table.concat(lines, "\n")
end

-- Cette méthode permet de mesurer la distance parcourue avant le premier accroc (tick qui perd plus de 5 % de
-- vitesse sur la rampe) : surfeur posé sur chaque face des deux U en 20 points, vitesse v0 le long du U (un sens sur
-- deux), 1 s au plus.
function Probe.freePath(v0)
	local wm = world()
	local hold = holder(12)
	local clean, n, where = 0, 0, {}
	for _, zs in { -1, 1 } do
		for _, inner in { true, false } do
			for k = 0, 19 do
				local x = -270 + k * 28.4
				local vx = if k % 2 == 0 then v0 else -v0
				local st = placed(wm, zs, inner, x, 9, vx)
				if st then
					local last, prev, travel, caught = st.motor.cframe.Position, math.abs(vx), 0, false
					for _ = 1, 64 do
						tick(st, hold, {})
						local pos = st.motor.cframe.Position
						travel += (pos - last).Magnitude
						last = pos
						local v = st.motor.velocity.Magnitude
						if prev > 20 and (prev - v) / prev > 0.05 and st.motor.surfNormal then
							caught = true
							table.insert(
								where,
								string.format(
									"x %.0f %s (%.0f studs)",
									pos.X - OFFSET.X,
									if inner then "int" else "ext",
									travel
								)
							)
							break
						end
						prev = v
						if not st.motor.surfNormal and travel > 20 then
							break
						end
					end
					n += 1
					if not caught then
						clean += 1
					end
				end
			end
		end
	end
	wm:Destroy()
	return string.format(
		"%s, %d studs/s : %d/%d essais sans accroc%s",
		NAME,
		v0,
		clean,
		n,
		if #where > 0 then " ; accrocs : " .. table.concat(where, ", ") else ""
	)
end

-- Cette méthode permet de relever la première surface touchée (rampe ou sol plus bas) par un joueur lâché avec une
-- vitesse donnée, qui marche dans ce sens tant qu'il est au sol au départ ; renvoie une ligne de bilan.
local function firstContact(wm, map, boosts, pos, vel, minTime)
	local st = surfer(wm, pos, vel, false)
	local walk = if vel.Magnitude > 0 then Vector3.new(vel.X, 0, vel.Z).Unit else Vector3.zero
	for _ = 1, 64 * 6 do
		local _, grounded = tick(st, function(s, g)
			if g and s.time < 0.8 then
				return walk, if walk.Magnitude > 0 then Config.RUN_SPEED else 0
			end
			return Vector3.zero, 0
		end, boosts)
		local p = st.motor.cframe.Position
		if st.motor.surfNormal and st.time > minTime then
			local n = st.motor.surfNormal
			return string.format(
				"touche une rampe à %.2f s en (%.0f, %.0f, %.0f), normale (%.2f, %.2f, %.2f), %.0f studs/s",
				st.time,
				p.X - OFFSET.X,
				p.Y,
				p.Z - OFFSET.Z,
				n.X,
				n.Y,
				n.Z,
				st.motor.velocity.Magnitude
			)
		elseif grounded and st.time > math.max(minTime, 0.8) and p.Y < pos.Y - 10 then
			return string.format(
				"retombe au sol en (%.0f, %.0f, %.0f) à %.2f s",
				p.X - OFFSET.X,
				p.Y,
				p.Z - OFFSET.Z,
				st.time
			)
		end
		if p.Y < (map:GetAttribute("KillHeight") or -1e9) then
			return string.format("MORT à %.2f s", st.time)
		end
	end
	return "rien en 6 s"
end

-- Cette méthode permet d'essayer chaque lanceur (joueur posé sur le disque, sans appui en l'air).
function Probe.launchers()
	local wm, map, boosts = world()
	local lines = { NAME .. " : lanceurs (sans appui en l'air)" }
	for _, b in boosts do
		if b.kind == "Launcher" then
			local p = b.part.Position
			local floorY = p.Y - b.part.Size.Y / 2
			local res = firstContact(wm, map, boosts, Vector3.new(p.X, floorY + 2.4, p.Z), Vector3.zero, 0.2)
			table.insert(lines, string.format("  %s : %s", b.part.Name, res))
		end
	end
	wm:Destroy()
	return table.concat(lines, "\n")
end

-- Cette méthode permet de vérifier la sortie des sommets : un joueur part de devant la cabine et marche vers le bord
-- nord puis le bord sud du sommet ; relève où il atterrit.
function Probe.decks()
	local wm, map, boosts = world()
	local lines = { NAME .. " : sorties des sommets (marche vers le bord)" }
	for _, d in { { DECK_X, DECK_Z, "ouest" }, { -DECK_X, -DECK_Z, "est" } } do
		for _, dir in { -1, 1 } do
			local pos = OFFSET + Vector3.new(d[1] + 15, DECK_TOP + 2.4, d[2] + dir * 15)
			local res = firstContact(wm, map, boosts, pos, Vector3.new(0, 0, dir * 30), 0.1)
			table.insert(
				lines,
				string.format("  sommet %s, bord %s : %s", d[3], if dir < 0 then "nord" else "sud", res)
			)
		end
	end
	wm:Destroy()
	return table.concat(lines, "\n")
end

return Probe
