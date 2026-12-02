--!nocheck
-- Mesures de surf sur le Huit (#636, docs/maps.md « Le Huit ») : le mouvement du jeu (CharacterMotor, ticks de 64 Hz,
-- boosts comme BoostSystem) piloté par un surfeur automatique, sur une copie de la map rangée dans un WorldModel
-- (comme les plans des bots, #605 : deux variantes de facettes posées au même endroit ne se gênent pas).
-- À coller dans execute_luau (MCP Studio, mode Edit, plugin Rojo connecté au worktree), suivi d'un appel, par ex. :
--   <ce fichier>  return Probe.freePath("Huit", 250)    -- distance avant accroc aux arêtes, 2 faces × 26 points
--   <ce fichier>  return Probe.control()               -- témoin : dalle unique contre facettes planes
--   <ce fichier>  task.spawn(function() print(Probe.loop("Huit")) end)  -- tour depuis le perchoir ouest (long :
--                 lancé en tâche, résultat lu par get_console_output, cf. CLAUDE.md « Appels MCP courts »)
--   <ce fichier>  return Probe.launchers("Huit", true)    -- lanceurs, avec réorientation en l'air (air strafe)
-- Jointures de surf (#637) : chaque mesure se joue avec le passage des jointures coupé (« avant ») puis actif
-- (« après », WallSlide.seamFix), dans la même session ; lancées en tâche, résultat lu par get_console_output :
--   <ce fichier>  task.spawn(function() print(Probe.compare("Huit")) end)  -- témoins, accrocs 150/250, énergie
--   <ce fichier>  task.spawn(function() print(Probe.regress("Dizzy", 120)) end)  -- non-régression d'une autre map
-- Chaque appel dure quelques secondes de calcul (pas d'attente) et rend son bilan en texte. Rien n'est laissé dans la
-- place : la copie est détruite à la fin.

local RS = game:GetService("ReplicatedStorage")
-- Mouvement chargé depuis une copie fraîche de son dossier : le cache de require de Studio (MCP, barre de commande)
-- garde sinon la version d'un appel précédent, même après une synchro Rojo, et la mesure « après » tourne avec
-- l'ancien code (#637). La copie est retirée dès les modules chargés.
local movementCopy = RS.Shared.movement:Clone()
movementCopy.Name = "HuitProbeMovement"
movementCopy.Parent = game:GetService("ServerStorage")
local CharacterMotor = require(movementCopy.CharacterMotor)
local WallSlide = require(movementCopy.WallSlide)
movementCopy:Destroy()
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
	local maps = workspace:FindFirstChild("Maps")
	local src = maps and maps:FindFirstChild(mapName)
	assert(src, "map absente de Workspace.Maps : " .. mapName)
	-- copie laissée par un appel interrompu (erreur) : retirée, rien ne doit rester dans la place
	for _, old in game:GetService("ServerStorage"):GetChildren() do
		if old.Name == "HuitProbeWorld" then
			old:Destroy()
		end
	end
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
				b.part:GetAttribute("TargetSpeed"),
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

-- Cette méthode permet de poser un surfeur collé à une face (boîte à 0,02 stud, vitesse dans le plan de la face, le
-- long de la crête) au paramètre t, sur la face `sgn` (+1 ou -1), 9 studs sous la crête.
local function placed(wm, t, sgn, v0)
	local c, d = crest(t), deriv(t)
	local side = Vector3.new(-d.Z, 0, d.X).Unit * sgn
	local a = math.rad(57)
	local onFace = c + side * (9 * math.cos(a)) - Vector3.new(0, 9 * math.sin(a), 0)
	local ray = wm:Raycast(onFace + side * 5 + Vector3.new(0, 5, 0), -(side * 5 + Vector3.new(0, 5, 0)) * 2)
	if not ray then
		return nil
	end
	local nn = ray.Normal
	local sup = 0.95 * (math.abs(nn.X) + math.abs(nn.Z)) + 2.4 * math.abs(nn.Y)
	local dir = (d.Unit - nn * d.Unit:Dot(nn)).Unit
	local s = surfer(wm, ray.Position + nn * (sup + 0.02), dir * v0, true)
	s.t, s.tUn = t, t
	return s
end

-- Cette méthode permet de mesurer la distance parcourue avant le premier accroc (tick qui perd plus de 5 % de
-- vitesse) : surfeur posé sur la face (placed) qui tient sa hauteur, 2 faces × 26 points de la boucle. Rend la
-- médiane, le minimum, le nombre d'essais sans accroc et la perte moyenne par accroc (mesures de #637).
function Probe.freePath(mapName, v0)
	local wm = world(mapName)
	local hold = holder(12, false)
	local paths, drops, clean, n = {}, {}, 0, 0
	for k = 0, 25 do
		for _, sgn in { 1, -1 } do
			local s = placed(wm, (k + 0.5) / 26 * TAU, sgn, v0)
			if s then
				local last, prev, travel, caught = s.motor.cframe.Position, v0, 0, false
				for _ = 1, 64 do
					tick(s, hold, {})
					local pos = s.motor.cframe.Position
					travel += (pos - last).Magnitude
					last = pos
					local v = s.motor.velocity.Magnitude
					if (prev - v) / prev > 0.05 then
						caught = true
						table.insert(drops, (prev - v) / prev)
						break
					end
					prev = v
					if not s.motor.surfNormal and travel > 20 then
						break
					end
				end
				n += 1
				table.insert(paths, travel)
				if not caught then
					clean += 1
				end
			end
		end
	end
	wm:Destroy()
	table.sort(paths)
	local sum = 0
	for _, x in drops do
		sum += x
	end
	return string.format(
		"%s, %d studs/s : avant accroc médiane %.0f studs (min %.0f), %d/%d essais sans accroc, perte par accroc %.0f %%",
		mapName,
		v0,
		paths[math.ceil(#paths / 2)],
		paths[1],
		clean,
		n,
		if #drops > 0 then sum / #drops * 100 else 0
	)
end

-- Cette méthode permet de poser les coins d'un triangle (même découpe que Ridge.triangleWedges) dans un monde de
-- témoin.
local function wedgesOfTri(a, b, c, n, thick, parent)
	local pts = { a, b, c }
	local best, bi = -1, 1
	for i = 1, 3 do
		local dd = (pts[i % 3 + 1] - pts[i]).Magnitude
		if dd > best then
			best, bi = dd, i
		end
	end
	local p, q, r = pts[bi], pts[bi % 3 + 1], pts[(bi + 1) % 3 + 1]
	local u = (q - p).Unit
	local foot = p + u * (r - p):Dot(u)
	local rf = r - foot
	local h = rf.Magnitude
	local y = rf / h
	for _, x in { p, q } do
		local fx = x - foot
		local len = fx.Magnitude
		if len > 0.002 then
			local z = -fx / len
			local w = Instance.new("WedgePart")
			w.Anchored = true
			w.Size = Vector3.new(thick, h, len)
			w.CFrame = CFrame.fromMatrix(foot + rf / 2 + fx / 2 - n * (thick / 2), y:Cross(z), y, z)
			w.Parent = parent
		end
	end
end

-- Cette méthode permet de comparer, sur une rampe droite à 57° de 600 studs le long de X, une dalle d'un seul tenant
-- (« slab ») et la même surface plane coupée en facettes de 8 studs en coins (« facets », aucun pli) : accrocs sur
-- 10 essais de 0,5 s à 250 studs/s sans appui. Montre que l'accroc vient des arêtes entre pièces, pas des plis.
function Probe.control()
	local out = {}
	for _, kind in { "slab", "facets" } do
		local wm = Instance.new("WorldModel")
		wm.Name = "HuitProbeWorld" -- retiré par world() s'il reste après une erreur
		wm.Parent = game:GetService("ServerStorage")
		local a = math.rad(57)
		local H, W = 40, 40 / math.tan(a)
		local n = Vector3.new(0, math.cos(a), math.sin(a))
		if kind == "slab" then
			local p = Instance.new("Part")
			p.Anchored = true
			p.Size = Vector3.new(600, 0.6, H / math.sin(a))
			p.CFrame = CFrame.fromMatrix(Vector3.new(300, -H / 2, W / 2) - n * 0.3, Vector3.new(1, 0, 0), n)
			p.Parent = wm
		else
			for i = 0, 74 do
				local c0, c1 = Vector3.new(i * 8, 0, 0), Vector3.new(i * 8 + 8, 0, 0)
				local s0, s1 = c0 + Vector3.new(0, -H, W), c1 + Vector3.new(0, -H, W)
				wedgesOfTri(c0, c1, s0, n, 0.6, wm)
				wedgesOfTri(c1, s1, s0, n, 0.6, wm)
			end
		end
		local catches, travel, surfTicks = 0, 0, 0
		for k = 0, 9 do
			local ray = wm:Raycast(Vector3.new(20 + k * 3.3, 5, 30), Vector3.new(0, -50, -50))
			if not ray then
				continue
			end
			local nn = ray.Normal
			local sup = 0.95 * (math.abs(nn.X) + math.abs(nn.Z)) + 2.4 * math.abs(nn.Y)
			local s = surfer(wm, ray.Position + nn * (sup + 0.02), Vector3.new(250, 0, 0), true)
			local prev, last = 250, s.motor.cframe.Position
			for _ = 1, 32 do
				tick(s, NO_INPUT, {})
				local pos = s.motor.cframe.Position
				travel += (pos - last).Magnitude
				last = pos
				local v = s.motor.velocity.Magnitude
				if (prev - v) / prev > 0.05 then
					catches += 1
				end
				if s.motor.surfNormal then
					surfTicks += 1
				end
				prev = v
			end
		end
		table.insert(
			out,
			string.format("%-6s : %d accrocs sur %.0f studs, %d/320 ticks en surf", kind, catches, travel, surfTicks)
		)
		wm:Destroy()
	end
	return table.concat(out, "\n")
end

-- Cette méthode permet de vérifier qu'un vrai mur au bout haut d'une rampe arrête toujours le surfeur, lorsqu'il
-- monte dedans (dalle unique puis facettes, avant/après) : hauteur atteinte et vitesse finale doivent rester égales.
function Probe.wallTop()
	local out = {}
	local a = math.rad(57)
	local H, W = 40, 40 / math.tan(a)
	local n = Vector3.new(0, math.cos(a), math.sin(a))
	local up = Vector3.new(0, math.sin(a), -math.cos(a)) -- vers le haut de la pente (vers z = 0)
	for _, kind in { "slab", "facets" } do
		local row = {}
		for _, on in { false, true } do
			WallSlide.seamFix = on
			local wm = Instance.new("WorldModel")
			wm.Name = "HuitProbeWorld"
			wm.Parent = game:GetService("ServerStorage")
			if kind == "slab" then
				local p = Instance.new("Part")
				p.Anchored = true
				p.Size = Vector3.new(200, 0.6, H / math.sin(a))
				p.CFrame = CFrame.fromMatrix(Vector3.new(100, -H / 2, W / 2) - n * 0.3, Vector3.new(1, 0, 0), n)
				p.Parent = wm
			else
				for i = 0, 24 do
					local c0, c1 = Vector3.new(i * 8, 0, 0), Vector3.new(i * 8 + 8, 0, 0)
					local s0, s1 = c0 + Vector3.new(0, -H, W), c1 + Vector3.new(0, -H, W)
					wedgesOfTri(c0, c1, s0, n, 0.6, wm)
					wedgesOfTri(c1, s1, s0, n, 0.6, wm)
				end
			end
			local wall = Instance.new("Part") -- mur vertical au bout haut, face vers la rampe (+Z)
			wall.Anchored = true
			wall.Size = Vector3.new(200, 30, 2)
			wall.CFrame = CFrame.new(100, 5, -1)
			wall.Parent = wm
			local ray = wm:Raycast(Vector3.new(60, 5, 25), Vector3.new(0, -50, -50))
			local nn = ray.Normal
			local sup = 0.95 * (math.abs(nn.X) + math.abs(nn.Z)) + 2.4 * math.abs(nn.Y)
			local s = surfer(wm, ray.Position + nn * (sup + 0.02), Vector3.new(120, 0, 0) + up * 150, true)
			local maxY = -math.huge
			for _ = 1, 48 do
				tick(s, NO_INPUT, {})
				maxY = math.max(maxY, s.motor.cframe.Position.Y)
			end
			local v = s.motor.velocity
			table.insert(row, string.format("%s y max %.2f, vitesse finale %.0f (vers le mur %.1f)", if on then "après" else "avant", maxY, v.Magnitude, -v.Z))
			wm:Destroy()
		end
		WallSlide.seamFix = true
		table.insert(out, string.format("mur en haut, %s : %s", kind, table.concat(row, " | ")))
	end
	return table.concat(out, "\n")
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

-- Cette méthode permet de faire un tour complet depuis le perchoir ouest (repères MARKS, sens +t) : le surfeur sort du
-- perchoir à la course vers l'arête, se laisse tomber, puis tient sa hauteur (`depth` studs sous la crête, 10 par défaut) ; relève la
-- vitesse aux repères, les boosts, les décrochages et la fin (mort, arrêt, tour fini).
function Probe.loop(mapName, depth)
	local wm, map, boosts = world(mapName)
	local sx = -1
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
		string.format("%s : tour depuis le perchoir ouest, surfeur à %d studs sous la crête", mapName, depth or 10),
	}
	local mi, startT = 1, nil
	local air = 0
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
			local tt = s.tUn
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

-- Cette méthode permet de mesurer l'énergie (½v² + g·h) d'un surfeur posé à `v0` sur la face `sgn`, lorsqu'il suit le
-- Huit entre les deux trous (t 1,36 → 4,34), sans boost : sans perte, elle reste constante (#637).
function Probe.energy(mapName, v0, sgn)
	local wm = world(mapName)
	local t0, t1 = 1.36, 4.34
	local s = placed(wm, t0, sgn, v0)
	if not s then
		wm:Destroy()
		return string.format("%s, énergie face %d : placement impossible", mapName, sgn)
	end
	local hold = holder(12, false)
	local e0, ke0 = energy(s), v0 * v0 / 2
	local prev, catches, air = v0, 0, 0
	local result = "temps écoulé"
	for _ = 1, 64 * 30 do
		tick(s, hold, {})
		local v = s.motor.velocity.Magnitude
		if prev > 1 and (prev - v) / prev > 0.05 then
			catches += 1
		end
		prev = v
		air = if s.motor.surfNormal then 0 else air + 1
		if s.tUn >= t1 then
			result = "arrivé"
			break
		elseif s.motor.cframe.Position.Y < 0 then
			result = "chute"
			break
		elseif v < 5 then
			result = "arrêt"
			break
		elseif air > 64 then
			result = "quitte la rampe"
			break
		end
	end
	local e1 = energy(s)
	wm:Destroy()
	return string.format(
		"%s, énergie face %+d, %d studs/s : %s à t %.2f en %.1f s ; ΔE/g %+.1f studs (%+.1f %% de ½v0²) ; %d accrocs ; vitesse finale %.0f ; appui %d/%d ticks",
		mapName,
		sgn,
		v0,
		result,
		s.t,
		s.time,
		(e1 - e0) / G,
		(e1 - e0) / ke0 * 100,
		catches,
		s.motor.velocity.Magnitude,
		s.inputTicks,
		math.floor(s.time / DT + 0.5)
	)
end

-- Cette méthode permet de jouer `fn` avec le passage des jointures coupé (« avant ») puis actif (« après ») ; le
-- réglage revient toujours à actif, même après une erreur.
local function beforeAfter(fn)
	local out = {}
	for _, on in { false, true } do
		WallSlide.seamFix = on
		local ok, res = pcall(fn)
		WallSlide.seamFix = true
		table.insert(out, (if on then "== APRÈS\n" else "== AVANT\n") .. tostring(if ok then res else "ERREUR " .. res))
	end
	return table.concat(out, "\n")
end

-- Cette méthode permet de jouer toutes les mesures de #637 avant/après : témoins dalle unique et facettes planes,
-- distance avant accroc à 150 et 250 studs/s, énergie sur un demi-tour (deux faces).
function Probe.compare(mapName)
	return beforeAfter(function()
		local out = { Probe.control() }
		for _, v0 in { 150, 250 } do
			table.insert(out, Probe.freePath(mapName, v0))
		end
		for _, sgn in { 1, -1 } do
			table.insert(out, Probe.energy(mapName, 250, sgn))
		end
		return table.concat(out, "\n")
	end)
end

-- Cette méthode permet de vérifier que le passage des jointures ne change rien ailleurs, lorsqu'on rejoue avant/après
-- `n` essais de 0,5 s tirés sur une map (surfeur sur les rampes, sauteur à 250 studs/s sur les sols).
function Probe.regress(mapName, n)
	local wm, map = world(mapName)
	local cf, size = map:GetBoundingBox()
	local rng = Random.new(637)
	local pts, tries = {}, 0
	while #pts < n and tries < n * 50 do
		tries += 1
		local top = cf.Position
			+ Vector3.new((rng:NextNumber() - 0.5) * size.X, size.Y / 2 + 5, (rng:NextNumber() - 0.5) * size.Z)
		local ray = wm:Raycast(top, Vector3.new(0, -size.Y - 10, 0))
		if ray and ray.Instance.CanCollide and ray.Normal.Y >= Config.SURF_NORMAL_MIN then
			local nn = ray.Normal
			local surf = nn.Y < Config.SURF_NORMAL_Y
			local pos, vel
			if surf then
				local sup = 0.95 * (math.abs(nn.X) + math.abs(nn.Z)) + 2.4 * math.abs(nn.Y)
				pos = ray.Position + nn * (sup + 0.02)
				vel = Vector3.yAxis:Cross(nn).Unit * (if rng:NextNumber() < 0.5 then 250 else -250)
			else
				local a = rng:NextNumber() * TAU
				pos = ray.Position + Vector3.new(0, 2.4 + 0.5, 0)
				vel = Vector3.new(math.cos(a) * 250, 30, math.sin(a) * 250)
			end
			table.insert(pts, { pos = pos, vel = vel, surf = surf })
		end
	end
	-- Cette méthode permet de jouer un essai (0,5 s sans appui) et de rendre sa position, sa vitesse et ses accrocs.
	local function run(p)
		local s = surfer(wm, p.pos, p.vel, true)
		local prev, catches = p.vel.Magnitude, 0
		for _ = 1, 32 do
			tick(s, NO_INPUT, {})
			local v = s.motor.velocity.Magnitude
			if prev > 1 and (prev - v) / prev > 0.05 then
				catches += 1
			end
			prev = v
		end
		return s.motor.cframe.Position, s.motor.velocity.Magnitude, catches
	end
	local stats = { surf = { 0, 0, 0, 0, 0 }, sol = { 0, 0, 0, 0, 0 } } -- essais, identiques, accrocs avant/après, plus lents
	local worse = {}
	for _, p in pts do
		WallSlide.seamFix = false
		local okA, posA, vA, cA = pcall(run, p)
		WallSlide.seamFix = true
		local okB, posB, vB, cB = pcall(run, p)
		if okA and okB then
			local st = stats[if p.surf then "surf" else "sol"]
			st[1] += 1
			if (posA - posB).Magnitude < 0.05 and math.abs(vA - vB) < 0.5 then
				st[2] += 1
			end
			st[3] += cA
			st[4] += cB
			if vB < vA * 0.99 - 0.5 then
				st[5] += 1
				if #worse < 8 then
					table.insert(
						worse,
						string.format(
							"  plus lent après : %s (%.0f, %.0f, %.0f) %.0f → %.0f studs/s",
							if p.surf then "surf" else "sol",
							p.pos.X,
							p.pos.Y,
							p.pos.Z,
							vA,
							vB
						)
					)
				end
			end
		end
	end
	wm:Destroy()
	local lines = { string.format("%s : %d points (graine 637), 0,5 s sans appui, avant/après", mapName, #pts) }
	for _, k in { "surf", "sol" } do
		local st = stats[k]
		table.insert(
			lines,
			string.format(
				"  %-4s : %d essais, %d identiques, accrocs %d → %d, %d plus lents après",
				k,
				st[1],
				st[2],
				st[3],
				st[4],
				st[5]
			)
		)
	end
	for _, w in worse do
		table.insert(lines, w)
	end
	return table.concat(lines, "\n")
end

return Probe
