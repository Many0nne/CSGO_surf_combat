--!nocheck
-- Mesures de surf sur le Huit (#636, docs/maps.md « Le Huit ») : le mouvement du jeu (CharacterMotor, ticks de 64 Hz,
-- boosts comme BoostSystem) piloté par un surfeur automatique, sur une copie de la map rangée dans un WorldModel
-- (comme les plans des bots, #605 : deux variantes de facettes posées au même endroit ne se gênent pas).
-- À coller dans execute_luau (MCP Studio, mode Edit, plugin Rojo connecté au worktree), suivi d'un appel, par ex. :
--   <ce fichier>  return Probe.joints("Huit")            -- perte aux jointures, sans appui, 2 faces × 26 points
--   <ce fichier>  return Probe.loop("Huit", "W")          -- tour complet depuis le perchoir ouest
--   <ce fichier>  return Probe.launchers("Huit", true)    -- lanceurs, avec réorientation en l'air (air strafe)
-- Chaque appel dure quelques secondes de calcul (pas d'attente) et rend son bilan en texte. Rien n'est laissé dans la
-- place : la copie est détruite à la fin.

local RS = game:GetService("ReplicatedStorage")
local CharacterMotor = require(RS.Shared.movement.CharacterMotor)
local Config = require(RS.Shared.MovementConfig)
local MapRules = require(RS.Shared.MapRules)
local PhysicsUtils = require(RS.Shared.PhysicsUtils)
local StepTiming = require(RS.Shared.StepTiming)
local RampSim = require(game:GetService("ServerScriptService").Server.bots.RampSim)

local Probe = {}
local DT = StepTiming.TICK
local G = -Config.GRAVITY
local CX, CZ, Y0, Y2, Y1 = 650, 760, 245, 85, 45 -- courbe de build_huit.luau
local TAU = 2 * math.pi

-- Cette méthode permet de donner le point de la crête au paramètre t (même courbe que build_huit.luau).
local function crest(t)
	return Vector3.new(CX * math.cos(t), Y0 + Y2 * math.cos(2 * t) + Y1 * math.sin(t), CZ * math.sin(t) * math.cos(t))
end

-- Cette méthode permet de donner la tangente (non normée) de la crête au paramètre t.
local function deriv(t)
	return Vector3.new(-CX * math.sin(t), -2 * Y2 * math.sin(2 * t) + Y1 * math.cos(t), CZ * math.cos(2 * t))
end

local SAMPLES = {}
for i = 0, 3999 do
	local t = i / 4000 * TAU
	SAMPLES[i + 1] = { t = t, p = crest(t) }
end

-- Cette méthode permet de trouver le paramètre de la crête le plus proche d'un point (3D : les deux passages du centre
-- sont à 90 studs l'un de l'autre), autour de `hint` s'il est donné.
local function nearestT(p, hint)
	local best, bt = math.huge, 0
	if hint then
		for k = -60, 60 do
			local t = hint + k * 0.0005
			local d = (crest(t) - p).Magnitude
			if d < best then
				best, bt = d, t
			end
		end
		if math.abs(bt - hint) < 0.029 then
			return bt, best
		end
	end
	for _, s in SAMPLES do
		local d = (s.p - p).Magnitude
		if d < best then
			best, bt = d, s.t
		end
	end
	for k = -20, 20 do
		local t = bt + k * TAU / 4000 / 20
		local d = (crest(t) - p).Magnitude
		if d < best then
			best = d
			bt = t
		end
	end
	return bt, best
end

-- Cette méthode permet de copier une map de Workspace.Maps dans un WorldModel hors du Workspace lorsqu'une mesure
-- commence ; renvoie le monde, la map copiée et ses boosts.
local function world(mapName)
	local src = workspace:WaitForChild("Maps"):FindFirstChild(mapName)
	assert(src, "map absente de Workspace.Maps : " .. mapName)
	local wm = Instance.new("WorldModel")
	wm.Name = "HuitProbeWorld"
	wm.Parent = game:GetService("ServerStorage")
	local map = src:Clone()
	map.Parent = wm
	local boosts = {}
	local f = map:FindFirstChild("Boosts")
	for _, b in f and f:GetChildren() or {} do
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
	return { motor = motor, ci = motor:standInfo(), time = 0, tUn = nil, t = nil, inputTicks = 0, events = {} }
end

-- Cette méthode permet de jouer un tick du mouvement avec l'intention donnée par `ctrl(s, grounded)` (direction,
-- vitesse voulue), puis les boosts de la map ; renvoie le type de boost déclenché.
local function tick(s, ctrl, boosts)
	local m = s.motor
	local gnd = m:beginTick(DT)
	local _, grounded, airborne = m:updateState(gnd, false)
	local wish, speed = ctrl(s, grounded)
	if wish.Magnitude > 0 then
		s.inputTicks += 1
	end
	if grounded then
		m:groundPhysics(gnd, wish, speed, DT, false, false, false)
	elseif airborne then
		m:airPhysics(wish, speed, DT, false)
	end
	m:move(gnd, DT, s.ci, CFrame.new(), grounded, airborne, false, false)
	s.time += DT
	local fired = nil
	local pos = m.cframe.Position
	for _, b in boosts do
		if MapRules.contains(b.part.CFrame, b.part.Size, pos, Config.CHAR_RADIUS) and s.time - b.last >= b.cooldown then
			local nv = MapRules.velocityAfter(
				b.kind,
				m.velocity,
				b.part:GetAttribute("Velocity"),
				b.part:GetAttribute("Boost"),
				b.part.CFrame.LookVector,
				Config.MAX_HORIZONTAL_SPEED
			)
			if nv then
				b.last = s.time
				local before = m.velocity
				m.velocity = PhysicsUtils.clampHorizontal(nv, Config.MAX_HORIZONTAL_SPEED)
				if b.kind ~= "Portal" then
					m:setAirborne()
				end
				fired = { name = b.part.Name, before = before, after = m.velocity }
			end
		end
	end
	m:endTick(grounded)
	-- paramètre de la crête suivi en continu (déroulé)
	local t = nearestT(pos, s.t)
	if s.t then
		local d = t - s.t
		d = (d + math.pi) % TAU - math.pi
		s.tUn += d
	else
		s.tUn = t
	end
	s.t = t
	return fired, grounded
end

-- Cette méthode permet de donner l'énergie par unité de masse (½v² + g·y de la racine).
local function energy(s)
	local v = s.motor.velocity
	return v:Dot(v) / 2 + G * s.motor.cframe.Position.Y
end

-- Cette méthode permet de donner la vitesse horizontale (celle du compteur) et la vitesse 3D.
local function speeds(s)
	local v = s.motor.velocity
	return math.sqrt(v.X * v.X + v.Z * v.Z), v.Magnitude
end

-- Surfeur qui tient sa hauteur : appuie vers la rampe (comme le bot de RampSim) tant qu'il est plus de `depth` studs
-- sous la crête, rien sinon. En l'air (hors rampe), il peut réorienter sa vitesse vers la crête (air strafe).
local function holder(depth, steer)
	return function(s, grounded)
		local m = s.motor
		if grounded then
			return Vector3.zero, 0
		end
		local n = m.surfNormal
		local pos = m.cframe.Position
		if n then
			local below = crest(s.t or nearestT(pos)).Y - pos.Y
			if below > depth then
				return Vector3.new(-n.X, 0, -n.Z).Unit, Config.RUN_SPEED
			end
			return Vector3.zero, 0
		end
		if steer and s.t then
			local v = m.velocity
			local vh = Vector3.new(v.X, 0, v.Z)
			if vh.Magnitude > 1 then
				local d = deriv(s.t)
				local th = Vector3.new(d.X, 0, d.Z).Unit
				if th:Dot(vh) < 0 then
					th = -th
				end
				local perp = th - vh.Unit * th:Dot(vh.Unit)
				if perp.Magnitude > 0.02 then
					return perp.Unit, Config.RUN_SPEED
				end
			end
		end
		return Vector3.zero, 0
	end
end

local NO_INPUT = function()
	return Vector3.zero, 0
end

-- Cette méthode permet de mesurer la perte d'énergie aux jointures des facettes, sans appui : surfeur lancé le long de
-- la crête à `v0` (250 par défaut), 9 studs sous la crête sur chaque face, en 26 points de la boucle ; énergie relevée
-- quand il est collé à la rampe depuis 4 ticks, puis 0,5 s plus tard. Rend une ligne par point et la moyenne.
function Probe.joints(mapName, v0)
	v0 = v0 or 250
	local wm, map, _ = world(mapName)
	local lines = {
		string.format(
			"%s (facettes %s), v0 %d, sans appui, 0,5 s par essai",
			mapName,
			tostring(map:GetAttribute("Facet")),
			v0
		),
	}
	local total, count, worstDrop = 0, 0, 0
	for k = 0, 25 do
		local t = (k + 0.5) / 26 * TAU
		for _, sgn in { 1, -1 } do
			local c = crest(t)
			local d = deriv(t)
			local side = Vector3.new(-d.Z, 0, d.X).Unit * sgn
			local a = math.rad(57)
			local onFace = c + side * (9 * math.cos(a)) - Vector3.new(0, 9 * math.sin(a), 0)
			local n = (side * math.sin(a) + Vector3.new(0, math.cos(a), 0)).Unit
			local s = surfer(wm, onFace + n * 3 + Vector3.new(0, 1.5, 0), d.Unit * v0, true)
			s.t = t
			s.tUn = t
			local stuck, e0, x0, ticks, maxStep = 0, nil, nil, 0, 0
			local prevH = nil
			for _ = 1, 200 do
				tick(s, NO_INPUT, {})
				local h = speeds(s)
				if prevH and prevH > 1 then
					maxStep = math.max(maxStep, (prevH - h) / prevH)
				end
				prevH = h
				if s.motor.surfNormal then
					stuck += 1
				else
					stuck = 0
					if e0 then
						break
					end
				end
				if not e0 and stuck >= 4 then
					e0, x0, maxStep = energy(s), s.motor.cframe.Position, 0
				elseif e0 then
					ticks += 1
					if ticks >= 32 then
						break
					end
				end
			end
			if e0 and ticks >= 32 then
				local e1 = energy(s)
				local travel = (s.motor.cframe.Position - x0).Magnitude
				local kin = e0 - G * x0.Y
				local rel = (e1 - e0) / kin * 100
				local per100 = rel / travel * 100
				total += per100
				count += 1
				worstDrop = math.max(worstDrop, maxStep)
				table.insert(
					lines,
					string.format(
						"  t %.2f face %+d y %3.0f : énergie %+.2f %% sur %.0f studs (%+.2f %%/100 studs), pire tick -%.2f %%",
						t,
						sgn,
						c.Y,
						rel,
						travel,
						per100,
						maxStep * 100
					)
				)
			else
				table.insert(lines, string.format("  t %.2f face %+d : décroché (%d ticks collé)", t, sgn, ticks))
			end
		end
	end
	table.insert(
		lines,
		string.format(
			"moyenne %+.3f %% d'énergie cinétique / 100 studs sur %d essais, pire tick -%.2f %%",
			total / math.max(count, 1),
			count,
			worstDrop * 100
		)
	)
	wm:Destroy()
	return table.concat(lines, "\n")
end

-- Repères du tour (sens +t depuis le bout ouest t = π) : paramètre déroulé et nom
local MARKS = {
	{ math.pi + 0.05, "départ du bout ouest" },
	{ 4.366, "trou 2 : départ" },
	{ 4.462, "trou 2 : arrivée" },
	{ 4.68, "avant croisement bas" },
	{ 4.75, "après croisement bas" },
	{ TAU, "bout est" },
	{ TAU + 1.224, "trou 1 : départ" },
	{ TAU + 1.319, "trou 1 : arrivée" },
	{ TAU + 1.54, "avant croisement haut" },
	{ TAU + 1.61, "après croisement haut" },
	{ TAU + math.pi, "bout ouest (tour complet)" },
}

-- Cette méthode permet de faire un tour complet depuis un perchoir (W ou E) : le surfeur sort du perchoir à la course
-- vers l'arête, se laisse tomber, puis tient sa hauteur (`depth` studs sous la crête, 10 par défaut) ; relève la
-- vitesse aux repères, les boosts, les décrochages et la fin (mort, arrêt, tour fini).
function Probe.loop(mapName, which, depth)
	which = which or "W"
	local wm, map, boosts = world(mapName)
	local sx = if which == "W" then -1 else 1
	local start = Vector3.new(sx * 688, 360 + 2.4, 0)
	local s = surfer(wm, start, Vector3.new(-sx * 30, 0, 0), false)
	local hold = holder(depth or 10, false)
	local touched = false
	local ctrl = function(st, grounded)
		if not touched then
			if st.motor.surfNormal then
				touched = true
			elseif grounded then
				return Vector3.new(-sx, 0, 0), Config.RUN_SPEED
			else
				return Vector3.zero, 0
			end
		end
		return hold(st, grounded)
	end
	local lines = {
		string.format(
			"%s : tour depuis le perchoir %s, surfeur à %d studs sous la crête",
			mapName,
			which,
			depth or 10
		),
	}
	local mi, startT, offT = 1, nil, 0
	local air, lastAirLog = 0, 0
	local maxH = 0
	for _ = 1, 64 * 60 do
		local fired = tick(s, ctrl, boosts)
		local pos = s.motor.cframe.Position
		local h, v3 = speeds(s)
		maxH = math.max(maxH, h)
		if touched and not startT then
			startT = s.tUn
			-- repères comptés depuis le premier contact, dans le sens où il part
			table.insert(
				lines,
				string.format("  contact à t %.3f (%.1f s), y %.0f, %.0f studs/s", s.t, s.time, pos.Y, h)
			)
			offT = if which == "W" then 0 else -math.pi
		end
		if fired then
			local bh = Vector3.new(fired.before.X, 0, fired.before.Z).Magnitude
			table.insert(
				lines,
				string.format("  %.1f s %s : %.0f → %.0f studs/s (horizontal)", s.time, fired.name, bh, h)
			)
		end
		if touched then
			if s.motor.surfNormal then
				if air > 6 then
					table.insert(
						lines,
						string.format(
							"    %.1f s reprise de la rampe après %.2f s en l'air, t %.3f, %.0f studs/s, %.0f sous la crête",
							s.time,
							air * DT,
							s.t,
							h,
							crest(s.t).Y - pos.Y
						)
					)
				end
				air = 0
			else
				air += 1
				if air == 7 then
					table.insert(
						lines,
						string.format("    %.1f s quitte la rampe à t %.3f, %.0f studs/s", s.time, s.t, h)
					)
				end
			end
			local tt = s.tUn + offT
			while mi <= #MARKS and tt >= MARKS[mi][1] do
				table.insert(
					lines,
					string.format(
						"  %-28s %5.1f s  t %.3f  y %3.0f  %3.0f studs/s (3D %3.0f)  E/g %.0f",
						MARKS[mi][2],
						s.time,
						s.t,
						pos.Y,
						h,
						v3,
						energy(s) / G
					)
				)
				mi += 1
			end
			if mi > #MARKS then
				table.insert(lines, string.format("  tour fini en %.1f s", s.time))
				break
			end
		end
		if pos.Y < (map:GetAttribute("KillHeight") or -1e9) then
			table.insert(
				lines,
				string.format("  MORT (chute) à %.1f s, t %.3f, dernière vitesse %.0f", s.time, s.t, h)
			)
			break
		end
		if touched and h < 5 and s.motor.surfNormal == nil and air > 64 then
			table.insert(lines, string.format("  arrêt à %.1f s", s.time))
			break
		end
	end
	table.insert(
		lines,
		string.format(
			"  vitesse horizontale max %.0f, ticks avec appui %d / %d",
			maxH,
			s.inputTicks,
			math.floor(s.time / DT)
		)
	)
	wm:Destroy()
	return table.concat(lines, "\n")
end

-- Cette méthode permet d'essayer chaque lanceur : le surfeur posé sur le disque, lancé, puis (steer) réoriente sa vitesse
-- vers la crête en l'air ; relève où il touche l'arête (paramètre, profondeur sous la crête, vitesse) et s'il y tient
-- encore 3 s plus tard en tenant sa hauteur.
function Probe.launchers(mapName, steer)
	local wm, map, boosts = world(mapName)
	local lines = {
		string.format("%s : lanceurs, %s", mapName, if steer then "réorientation en l'air" else "sans appui en l'air"),
	}
	for _, b in boosts do
		if b.kind == "Launcher" then
			local p = b.part.Position
			local floorY = p.Y - b.part.Size.Y / 2
			local s = surfer(wm, Vector3.new(p.X, floorY + 2.4, p.Z), Vector3.zero, false)
			local hold = holder(10, steer)
			local touched, after = nil, 0
			local result = "?"
			for _ = 1, 64 * 8 do
				local _, grounded = tick(s, hold, boosts)
				local pos = s.motor.cframe.Position
				local h = speeds(s)
				if not touched and s.motor.surfNormal then
					touched = s.time
					local d = deriv(s.t)
					local th = Vector3.new(d.X, 0, d.Z).Unit
					local v = s.motor.velocity
					local along = math.abs(Vector3.new(v.X, 0, v.Z):Dot(th))
					result = string.format(
						"touche l'arête à %.2f s, t %.3f, %.1f sous la crête, %.0f studs/s dont %.0f le long",
						s.time,
						s.t,
						crest(s.t).Y - pos.Y,
						h,
						along
					)
				elseif touched then
					after += DT
					if after >= 3 then
						result ..= string.format(
							" ; 3 s plus tard : %s, %.0f studs/s, t %.3f",
							if s.motor.surfNormal then "sur la rampe" else "en l'air",
							h,
							s.t
						)
						break
					end
				elseif grounded and s.time > 0.5 then
					result =
						string.format("retombé au sol en (%.0f, %.0f, %.0f) à %.1f s", pos.X, pos.Y, pos.Z, s.time)
					break
				end
				if pos.Y < (map:GetAttribute("KillHeight") or -1e9) then
					result ..= string.format(" ; MORT à %.1f s", s.time)
					break
				end
			end
			table.insert(lines, string.format("  %s : %s", b.part.Name, result))
		end
	end
	wm:Destroy()
	return table.concat(lines, "\n")
end

return Probe
