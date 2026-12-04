--!nocheck
-- Mesures de Ski2 (#649, docs/maps.md « Ski2 ») : le mouvement du jeu (CharacterMotor, ticks de 64 Hz, boosts comme
-- BoostSystem) joué sur une copie de la map rangée dans un WorldModel, sans joueur ni playtest.
-- À coller dans execute_luau (MCP Studio, mode Edit, plugin Rojo connecté au worktree), suivi d'un appel, par ex. :
--   <ce fichier>  task.spawn(function() print(Probe.surf("Ski2", 8)) end)  -- surf par forme (box, prism, shell, skin)
--   <ce fichier>  task.spawn(function() print(Probe.boosts("Ski2")) end)   -- chaque boost : où l'on retombe
--   <ce fichier>  task.spawn(function() print(Probe.firstRamps("Ski2")) end)  -- les deux premières rampes (#657)
--   <ce fichier>  task.spawn(function() print(Probe.portal("Ski2")) end)  -- passage de la tour du milieu (#657)
--   <table JOINTS>  <ce fichier>  task.spawn(function() _G.Ski2Out = Probe.joints("Ski2", JOINTS, 250, 0) end)  -- creux arrondis (#663)
--   <table JOINTS>  <ce fichier>  task.spawn(function() _G.Ski2Out = Probe.crest("Ski2", JOINTS[24], 28, 130, 230, true) end)
--     -- première rampe, touche de côté tenue : pertes de plus de 3 studs/s et prises de sol (#667)
-- Table JOINTS : `lune run tools/map/ski2_smooth_stats.luau --lua <fichier>` au commit e3ce9c45 (branche de #663,
-- 46 creux ; le 24e est le creux (-29, 165, -215) de la première rampe). Dernier argument `true` (joints, crest) :
-- contacts des Blockcast du tick fautif, pour lire la normale qui rabote la vitesse.
-- Sur la map de 21 000 pièces, get_console_output peut ne plus répondre (journal trop long) : ranger le bilan dans
-- _G (ex. `_G.Ski2Out = Probe.firstRamps("Ski2")` dans la tâche) et le relire par un execute_luau suivant.
-- Les mesures cèdent la main à Studio entre deux essais (task.wait) : les lancer en tâche et lire le bilan par
-- get_console_output, jamais en `return` direct. Sur Ski2 (8 400 pièces), un tick coûte plusieurs dizaines de ms :
-- 40 essais par forme ont figé Studio plus de 25 min sans pause (03/12/2026). Rien n'est laissé dans la place : la
-- copie est détruite à la fin.

local RS = game:GetService("ReplicatedStorage")
-- Mouvement chargé depuis une copie fraîche de son dossier (le cache de require de Studio garderait sinon la version
-- d'un appel précédent, cf. huit_probe dans l'historique, #637). `_G.Ski2ProbeMovement` (un autre dossier movement,
-- ex. une copie de celui de main rangée dans ServerStorage) mesure une autre version dans la même session (#667).
local movementCopy = (_G.Ski2ProbeMovement or RS.Shared.movement):Clone()
movementCopy.Name = "Ski2ProbeMovement"
movementCopy.Parent = game:GetService("ServerStorage")
local CharacterMotor = require(movementCopy.CharacterMotor)
movementCopy:Destroy()
local Config = require(RS.Shared.MovementConfig)
local MapRules = require(RS.Shared.MapRules)
local PhysicsUtils = require(RS.Shared.PhysicsUtils)
local StepTiming = require(RS.Shared.StepTiming)
local RampSim = require(game:GetService("ServerScriptService").Server.bots.RampSim)

local Probe = {}
local DT = StepTiming.TICK
local G = -Config.GRAVITY

-- Cette méthode permet de copier une map de Workspace.Maps dans un WorldModel hors du Workspace lorsqu'une mesure
-- commence ; renvoie le monde, la map copiée et ses boosts.
local function world(mapName)
	local maps = workspace:FindFirstChild("Maps")
	local src = maps and maps:FindFirstChild(mapName)
	assert(src, "map absente de Workspace.Maps : " .. mapName)
	for _, old in game:GetService("ServerStorage"):GetChildren() do
		if old.Name == "Ski2ProbeWorld" then
			old:Destroy()
		end
	end
	local wm = Instance.new("WorldModel")
	wm.Name = "Ski2ProbeWorld"
	wm.Parent = game:GetService("ServerStorage")
	local map = src:Clone()
	map.Parent = wm
	local boosts = {}
	local f = map:FindFirstChild("Boosts")
	for _, b in f and f:GetChildren() or {} do
		local kind = b:GetAttribute("Kind")
		local cd = b:GetAttribute("Cooldown") or MapRules.DEFAULT_COOLDOWN[kind] or 1
		table.insert(boosts, { part = b, kind = kind, cooldown = cd, last = -1e9 })
	end
	return wm, map, boosts
end

-- Cette méthode permet de créer un joueur simulé dans un monde, à une position (racine) et une vitesse données.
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

-- Cette méthode permet de noter les contacts des Blockcast du glissement (WallSlide) d'un joueur simulé lorsqu'on
-- cherche la normale qui rabote la vitesse (#667) : `s.log` reçoit une ligne par contact, à vider à chaque tick.
local function traceContacts(s, wm)
	s.log = {}
	local proxy = {}
	-- Cette méthode permet de balayer la boîte du joueur dans le monde lorsqu'on veut noter chaque contact rendu.
	function proxy.Blockcast(_, cf, size, dir, params)
		local r = wm:Blockcast(cf, size, dir, params)
		if r then
			local n = r.Normal
			table.insert(
				s.log,
				string.format(
					"n=(%.3f,%.3f,%.3f) dist=%.4f move=%.3f dir=(%.2f,%.2f,%.2f) %s@(%.1f,%.1f,%.1f)",
					n.X,
					n.Y,
					n.Z,
					r.Distance,
					dir.Magnitude,
					dir.Unit.X,
					dir.Unit.Y,
					dir.Unit.Z,
					r.Instance.ClassName,
					r.Position.X,
					r.Position.Y,
					r.Position.Z
				)
			)
		end
		return r
	end
	-- Cette méthode permet de tirer un rayon dans le monde lorsque le glissement en demande un (sans trace).
	function proxy.Raycast(_, ...)
		return wm:Raycast(...)
	end
	-- Cette méthode permet de balayer une sphère dans le monde lorsque le glissement en demande une (sans trace).
	function proxy.Spherecast(_, ...)
		return wm:Spherecast(...)
	end
	-- Cette méthode permet de lister les pièces qui chevauchent la sonde de pénétration lorsque le glissement teste une
	-- position (sans trace).
	function proxy.GetPartsInPart(_, ...)
		return wm:GetPartsInPart(...)
	end
	s.motor.wallSlide.world = proxy
end

-- Cette méthode permet de jouer un tick du mouvement avec l'intention donnée par `ctrl(s, grounded)` (direction,
-- vitesse voulue), puis les boosts de la map ; renvoie le boost déclenché (nom), si le joueur est au sol et le sol
-- détecté au début du tick (GroundInfo : pente, normale).
local function tick(s, ctrl, boosts)
	local m = s.motor
	local gnd = m:beginTick(DT)
	local _, grounded, airborne = m:updateState(gnd, false)
	local wish, speed = ctrl(s, grounded)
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
				m.velocity = PhysicsUtils.clampHorizontal(nv, Config.MAX_HORIZONTAL_SPEED)
				if b.kind ~= "Portal" then
					m:setAirborne()
				end
				fired = b.part.Name
			end
		end
	end
	m:endTick(grounded)
	return fired, grounded, gnd
end

-- Surfeur : appuie vers la rampe (touche de strafe vers la face), comme un joueur qui tient sa ligne.
local function intoRamp(s)
	local n = s.motor.surfNormal
	if n then
		local flat = Vector3.new(-n.X, 0, -n.Z)
		if flat.Magnitude > 1e-3 then
			return flat.Unit, Config.RUN_SPEED
		end
	end
	return Vector3.zero, 0
end

local NO_INPUT = function()
	return Vector3.zero, 0
end

-- Cette méthode permet de donner la médiane d'une liste de nombres.
local function median(t)
	if #t == 0 then
		return 0
	end
	table.sort(t)
	return t[math.ceil(#t / 2)]
end

-- Cette méthode permet de mesurer des passages en surf tirés au hasard sur les faces de surf de la map (rayons
-- verticaux sur la boîte de la map), classés par forme de brush (attribut Form posé par build_ski2.luau) : joueur posé
-- sur la face à 250 studs/s le long de la rampe, appui vers la face, jusqu'à 3 s. Un accroc = un tick qui perd plus de
-- 5 % de vitesse sur la rampe. Rend, par forme : essais, distance surfée (médiane), accrocs pour 100 studs, essais sans
-- accroc, vitesse à la sortie (médiane).
function Probe.surf(mapName, perForm)
	local wm, map = world(mapName)
	-- boîte du relevé (996 × 546 × 916, Y de 0 à 546), décalée comme la map : GetBoundingBox compterait les volumes et
	-- visuels hors de l'arène
	local offset = map:GetAttribute("SourceOffset") or Vector3.zero
	local cf = CFrame.new(Vector3.new(0, 273, 0) + offset)
	local size = Vector3.new(996, 546, 916)
	local rng = Random.new(649)
	-- formes : box, prism (exactes), shell (coque de #649), skin (peau de l'union, #657) ; la sonde mesure les deux
	-- versions de la map
	local pts, tries = { box = {}, prism = {}, shell = {}, skin = {} }, 0
	local function full()
		return #pts.prism >= perForm and #pts.shell + #pts.skin >= perForm and #pts.box >= math.min(perForm, 2)
	end
	while not full() and tries < perForm * 600 do
		tries += 1
		if tries % 500 == 0 then
			task.wait() -- rend la main à Studio (un appel MCP qui ne cède pas le fige, cf. CLAUDE.md)
		end
		local top = cf.Position
			+ Vector3.new((rng:NextNumber() - 0.5) * size.X, size.Y / 2 + 5, (rng:NextNumber() - 0.5) * size.Z)
		local ray = wm:Raycast(top, Vector3.new(0, -size.Y - 10, 0))
		if ray and ray.Instance:GetAttribute("Form") then
			local nn = ray.Normal
			local form = ray.Instance:GetAttribute("Form")
			if nn.Y < Config.SURF_NORMAL_Y and nn.Y > Config.SURF_NORMAL_MIN and pts[form] and #pts[form] < perForm then
				local sup = 0.95 * (math.abs(nn.X) + math.abs(nn.Z)) + 2.4 * math.abs(nn.Y)
				local along = Vector3.yAxis:Cross(nn).Unit * (if rng:NextNumber() < 0.5 then 250 else -250)
				table.insert(pts[form], { pos = ray.Position + nn * (sup + 0.02), vel = along })
			end
		end
	end
	local lines = { string.format("%s : passages en surf (graine 649, 250 studs/s, appui vers la face, 3 s)", mapName) }
	for _, form in { "box", "prism", "shell", "skin" } do
		local dists, exits, catches, clean, travel = {}, {}, 0, 0, 0
		local worst = {}
		for _, p in pts[form] do
			task.wait() -- un essai par image : Studio reste réactif
			local ok, err = pcall(function()
				local s = surfer(wm, p.pos, p.vel, true)
				local prev, dist, off, mine = p.vel.Magnitude, 0, 0, 0
				local last = s.motor.cframe.Position
				for i = 1, 192 do
					if i % 16 == 0 then
						task.wait()
					end
					tick(s, intoRamp, {})
					local pos = s.motor.cframe.Position
					local v = s.motor.velocity.Magnitude
					if s.motor.surfNormal then
						off = 0
						dist += Vector3.new(pos.X - last.X, 0, pos.Z - last.Z).Magnitude
						if prev > 1 and (prev - v) / prev > 0.05 then
							mine += 1
							if #worst < 4 then
								table.insert(
									worst,
									string.format(
										"    accroc (%.0f, %.0f, %.0f) relevé, %.0f → %.0f",
										pos.X - offset.X,
										pos.Y - offset.Y,
										pos.Z - offset.Z,
										prev,
										v
									)
								)
							end
						end
					else
						off += 1
						if off > 16 then
							break
						end
					end
					prev = v
					last = pos
				end
				table.insert(dists, dist)
				table.insert(exits, s.motor.velocity.Magnitude)
				catches += mine
				travel += dist
				if mine == 0 then
					clean += 1
				end
			end)
			if not ok then
				table.insert(worst, "    erreur : " .. tostring(err))
			end
		end
		table.insert(
			lines,
			string.format(
				"  %-5s : %d essais, %.0f studs surfés (médiane), %.2f accroc(s) / 100 studs, %d sans accroc,"
					.. " sortie %.0f studs/s (médiane)",
				form,
				#dists,
				median(dists),
				if travel > 0 then catches / travel * 100 else 0,
				clean,
				median(exits)
			)
		)
		for _, w in worst do
			table.insert(lines, w)
		end
	end
	wm:Destroy()
	return table.concat(lines, "\n")
end

-- Cette méthode permet de jouer chaque boost de la map : joueur lâché au centre du volume sans vitesse, sans appui,
-- jusqu'à ce qu'il se pose (ou 10 s) ; rend le boost déclenché, la vitesse donnée, le plus haut point des pieds et le
-- point d'arrivée.
function Probe.boosts(mapName)
	local wm, map, boosts = world(mapName)
	local off = map:GetAttribute("SourceOffset") or Vector3.zero
	local lines = {
		string.format(
			"%s : boosts (joueur lâché au centre du volume, sans appui ; coordonnées du relevé)",
			mapName
		),
	}
	for _, b in boosts do
		task.wait()
		for _, other in boosts do
			other.last = -1e9
		end
		local ok, err = pcall(function()
			local s = surfer(wm, b.part.Position, Vector3.zero, true)
			local fired, peak, given = nil, -math.huge, nil
			local landed = nil
			for i = 1, 640 do
				if i % 16 == 0 then
					task.wait()
				end
				local f, grounded = tick(s, NO_INPUT, boosts)
				if f and not fired then
					fired = f
					given = s.motor.velocity
				end
				local feet = s.motor.cframe.Position.Y - 4.765
				peak = math.max(peak, feet)
				if fired and grounded and i > 8 then
					landed = s.motor.cframe.Position - Vector3.new(0, 4.765, 0)
					break
				end
				if s.motor.cframe.Position.Y < 0 then
					break
				end
			end
			local pos = (landed or (s.motor.cframe.Position - Vector3.new(0, 4.765, 0))) - off
			table.insert(
				lines,
				string.format(
					"  %-18s %s : vitesse %s, pieds au plus haut %.1f, %s (%.0f, %.1f, %.0f) après %.2f s",
					b.part.Name,
					fired or "non déclenché",
					if given then string.format("(%.0f, %.0f, %.0f)", given.X, given.Y, given.Z) else "-",
					peak,
					if landed then "posé" else "pas posé",
					pos.X,
					pos.Y,
					pos.Z,
					s.time
				)
			)
		end)
		if not ok then
			table.insert(lines, "  " .. b.part.Name .. " : erreur " .. tostring(err))
		end
	end
	wm:Destroy()
	return table.concat(lines, "\n")
end

-- Cette méthode permet de donner l'énergie d'un joueur (½v² + g·(h − KillHeight), par unité de masse, positive) lorsqu'on
-- mesure une perte : monter une pente ralentit sans perte d'énergie, un accroc en fait perdre.
local function energy(m, floor)
	-- MovementConfig.GRAVITY est négatif : on prend sa valeur absolue (avant #663 le signe était faux)
	return 0.5 * m.velocity.Magnitude ^ 2 + math.abs(Config.GRAVITY) * (m.cframe.Position.Y - floor)
end

-- Cette méthode permet de mesurer des passages sur une rampe nommée (#657) : départs sur une grille de points (x, z du
-- relevé, rayon vertical depuis `fromY`, la face touchée doit être de surf), vitesse `speed` le long de la face dans le
-- sens `sense`, appui vers la face, 1,5 s. Seuls comptent les ticks au contact de la rampe (boîte `zone` du relevé :
-- { x0, x1, z0, z1 }). Un accroc = un tick qui perd plus de 2 % de l'énergie. Rend passages, distance au contact,
-- accrocs (les trois premiers situés) et perte d'énergie médiane et pire.
function Probe.ramp(mapName, label, starts, fromY, speed, sense, zone)
	local wm, map = world(mapName)
	local off = map:GetAttribute("SourceOffset") or Vector3.zero
	local floor = map:GetAttribute("KillHeight") or 0
	local runs, catches, dist, losses, firsts, errors = 0, 0, 0, {}, {}, {}
	for _, st in starts do
		task.wait()
		local ok, err = pcall(function()
			local ray = wm:Raycast(Vector3.new(st[1], fromY, st[2]) + off, Vector3.new(0, -60, 0))
			if not ray or ray.Instance.Name ~= "surf" then
				return
			end
			local nn = ray.Normal
			if nn.Y >= Config.SURF_NORMAL_Y or nn.Y <= Config.SURF_NORMAL_MIN then
				return
			end
			local sup = 0.95 * (math.abs(nn.X) + math.abs(nn.Z)) + 2.4 * math.abs(nn.Y)
			local along = Vector3.yAxis:Cross(nn).Unit
			if along:Dot(sense) < 0 then
				along = -along
			end
			local s = surfer(wm, ray.Position + nn * (sup + 0.02), along * speed, true)
			local e0, e1, prevE = nil, nil, nil
			local last = s.motor.cframe.Position
			runs += 1
			for i = 1, 96 do
				if i % 8 == 0 then
					task.wait()
				end
				tick(s, intoRamp, {})
				local m = s.motor
				local p = m.cframe.Position - off
				local e = energy(m, floor)
				if m.surfNormal and p.X >= zone[1] and p.X <= zone[2] and p.Z >= zone[3] and p.Z <= zone[4] then
					e0 = e0 or e
					e1 = e
					dist += (m.cframe.Position - last).Magnitude
					if prevE and (prevE - e) / prevE > 0.02 then
						catches += 1
						if #firsts < 3 then
							table.insert(firsts, string.format("(%.0f, %.0f, %.0f)", p.X, p.Y, p.Z))
						end
					end
					prevE = e
				else
					prevE = nil
				end
				last = m.cframe.Position
			end
			if e0 then
				table.insert(losses, (e1 - e0) / e0 * 100)
			end
		end)
		if not ok then
			table.insert(errors, tostring(err))
		end
	end
	wm:Destroy()
	table.sort(losses)
	return string.format(
		"  %s, %d studs/s : %d passages, %.0f studs au contact, %d accroc(s)%s, énergie %+.1f %% (médiane), %+.1f %% (pire)%s",
		label,
		speed,
		runs,
		dist,
		catches,
		if #firsts > 0 then " en " .. table.concat(firsts, ", ") else "",
		losses[math.ceil(#losses / 2)] or 0,
		losses[1] or 0,
		if #errors > 0 then string.format(" ; %d erreur(s), première : %s", #errors, errors[1]) else ""
	)
end

-- Cette méthode permet de mesurer les deux premières rampes depuis la salle d'apparition (#657) : la rampe 1 (descente
-- sous l'apparition, relevé x −41..10, z −271..5, faces ouest côté T et est côté CT) et la rampe 2 (face sud du rail en
-- Y, relevé x −67..34, z 19..56). L'arrivée en vol depuis le bout de la rampe 1 n'est pas mesurée ici : le départ
-- simulé (crête de la rampe 1, vitesse imposée) donnait les mêmes valeurs quelle que soit la map (docs/maps.md « Ski2 »).
function Probe.firstRamps(mapName)
	local lines = { mapName .. " : deux premières rampes (appui vers la face, 1,5 s par passage)" }
	local r1, r2 = {}, {}
	for z = -250, -10, 20 do
		for _, x in { -24, -20, -11, -7 } do
			table.insert(r1, { x, z })
		end
	end
	for x = -55, 25, 10 do
		for _, z in { 26, 34, 42 } do
			table.insert(r2, { x, z })
		end
	end
	local zone1, zone2 = { -41, 10, -275, 6 }, { -67, 34, 18, 57 }
	for _, sp in { 150, 250 } do
		table.insert(lines, Probe.ramp(mapName, "rampe 1 vers le nord", r1, 245, sp, Vector3.new(0, 0, 1), zone1))
	end
	for _, dir in { { "vers l'est", Vector3.new(1, 0, 0) }, { "vers l'ouest", Vector3.new(-1, 0, 0) } } do
		table.insert(lines, Probe.ramp(mapName, "rampe 2 " .. dir[1], r2, 130, 150, dir[2], zone2))
	end
	return table.concat(lines, "\n")
end

-- Cette méthode permet de mesurer le passage sous la tour du milieu (#657) : joueur à l'arrêt au centre du passage, puis
-- arrivant à 100 et 300 studs/s le long du passage (40 studs avant le boost, à mi-hauteur), sans appui. Rend la vitesse
-- horizontale avant, juste après le boost (sortie du volume) et où il se pose (ou touche une rampe) dans les 4 s.
function Probe.portal(mapName)
	local wm, map, boosts = world(mapName)
	local off = map:GetAttribute("SourceOffset") or Vector3.zero
	local target = Vector3.new(-17.3, 146.6, 238.6) + off
	local gate, best = nil, math.huge
	for _, b in boosts do
		local d = (b.part.Position - target).Magnitude
		if d < best then
			gate, best = b, d
		end
	end
	assert(gate and best < 20, "boost de la tour introuvable")
	local dir = if gate.part:GetAttribute("Kind") == "Portal"
		then gate.part.CFrame.LookVector
		else (gate.part:GetAttribute("Velocity") :: Vector3).Unit
	local lines = {
		string.format(
			"%s : passage de la tour (%s %s, sens (%.0f, %.0f, %.0f))",
			mapName,
			gate.part.Name,
			gate.part:GetAttribute("Kind"),
			dir.X,
			dir.Y,
			dir.Z
		),
	}
	local center = gate.part.Position
	for _, case in { { "à l'arrêt", 0 }, { "à 100 studs/s", 100 }, { "à 300 studs/s", 300 } } do
		task.wait()
		for _, b in boosts do
			b.last = -1e9
		end
		local ok, err = pcall(function()
			local start = if case[2] == 0 then center else center - dir * 40
			local s = surfer(wm, start, dir * case[2], true)
			-- Cette méthode permet de donner la vitesse horizontale d'un vecteur vitesse.
			local flat = function(v)
				return Vector3.new(v.X, 0, v.Z).Magnitude
			end
			local before, after, fired, landed = flat(s.motor.velocity), nil, nil, nil
			for i = 1, 256 do
				if i % 16 == 0 then
					task.wait()
				end
				local f, grounded = tick(s, NO_INPUT, boosts)
				if f and gate.last == s.time then
					fired = true
				end
				local inside =
					MapRules.contains(gate.part.CFrame, gate.part.Size, s.motor.cframe.Position, Config.CHAR_RADIUS)
				if fired and not inside and not after then
					after = flat(s.motor.velocity)
				end
				if after and (grounded or s.motor.surfNormal) then
					landed = s.motor.cframe.Position - off
					break
				end
			end
			table.insert(
				lines,
				string.format(
					"  %-14s : %.0f studs/s avant, %s après le boost, %s",
					case[1],
					before,
					if after then string.format("%.0f studs/s", after) else "non déclenché",
					if landed
						then string.format(
							"posé ou sur une rampe en (%.0f, %.0f, %.0f) relevé après %.2f s",
							landed.X,
							landed.Y,
							landed.Z,
							s.time
						)
						else "toujours en l'air à 4 s"
				)
			)
		end)
		if not ok then
			table.insert(lines, "  " .. case[1] .. " : erreur " .. tostring(err))
		end
	end
	wm:Destroy()
	return table.concat(lines, "\n")
end

-- Cette méthode permet de mesurer des passages sur chaque creux arrondi (#663) : `joints` est la table écrite par
-- `lune run tools/map/ski2_smooth_stats.luau --lua <fichier>` (à coller avant l'appel). Départ posé par rayon sur une
-- face, à 1,7 fois la longueur de l'arc (30 studs au plus), vitesse `speed` tangente vers le pli (`skew` : 0 en travers,
-- ±1 en biais), sans appui, 40 ticks. Un accroc = un tick qui perd plus de 1 % de l'énergie cinétique de départ
-- (énergie ½v² + g·h, g positif : MovementConfig.GRAVITY est négatif). Rend passages, passages sans accroc, accrocs,
-- pire tick (médiane, maximum), perte totale médiane, vitesse de sortie médiane, issues et les cinq pires passages.
-- Classement (#667) : passages dont le pire tick perd plus de 12 % (« coutures ») ou de 1 à 12 % (« plis »), et ticks de
-- chaque tranche. `trace` : contacts des Blockcast du pire tick des cinq pires passages.
function Probe.joints(mapName, joints, speed, skew, trace)
	local wm, map = world(mapName)
	local off = map:GetAttribute("SourceOffset") or Vector3.zero
	local g = math.abs(Config.GRAVITY)
	-- Cette méthode permet de donner l'énergie mécanique du joueur par unité de masse.
	local function mech(m)
		return 0.5 * m.velocity.Magnitude ^ 2 + g * m.cframe.Position.Y
	end
	local rows, states = {}, {}
	local seamTicks, foldTicks = 0, 0
	for ji, j in joints do
		for dir = 1, 2 do
			task.wait()
			local n, w, d, w2 = j.na, j.wa, j.da, j.wb
			if dir == 2 then
				n, w, d, w2 = j.nb, j.wb, j.db, j.wa
			end
			local dist = math.min(1.7 * d, 30)
			local u = n:Cross(w).Unit
			local target = j.at + off + w * dist - u * (skew * dist * 0.6)
			local row = {
				ji = ji,
				dir = dir,
				t = j.t,
				worst = 0,
				total = 0,
				mine = 0,
				exit = 0,
				state = "pas de surf au départ",
				log = nil,
			}
			local ok, err = pcall(function()
				local ray = wm:Raycast(target + n * 8, -n * 16)
				if not ray or ray.Instance.Name ~= "surf" then
					return
				end
				local hn = ray.Normal
				local sup = 0.95 * (math.abs(hn.X) + math.abs(hn.Z)) + 2.4 * math.abs(hn.Y)
				local heading = -w + u * (skew * 0.6)
				heading = (heading - hn * heading:Dot(hn)).Unit
				local s = surfer(wm, ray.Position + hn * (sup + 0.02), heading * speed, true)
				if trace then
					traceContacts(s, wm)
				end
				local k0 = 0.5 * speed * speed
				local e0 = mech(s.motor)
				local prev, airTicks = e0, 0
				row.state = "fin du temps"
				for i = 1, 40 do
					if i % 16 == 0 then
						task.wait()
					end
					local p0, v0 = s.motor.cframe.Position, s.motor.velocity
					if s.log then
						table.clear(s.log)
					end
					local _, grounded = tick(s, NO_INPUT, {})
					local e = mech(s.motor)
					local loss = (prev - e) / k0
					if loss > 0.12 then
						seamTicks += 1
					elseif loss > 0.01 then
						foldTicks += 1
					end
					if loss > 0.01 then
						row.mine += 1
					end
					if loss * 100 > row.worst then
						row.worst = loss * 100
						if s.log then
							local v1 = s.motor.velocity
							row.log = string.format(
								"tick %d en (%.2f, %.2f, %.2f) du relevé, v (%.1f, %.1f, %.1f) → (%.1f, %.1f, %.1f), surf %s\n          %s",
								i,
								p0.X - off.X,
								p0.Y - off.Y,
								p0.Z - off.Z,
								v0.X,
								v0.Y,
								v0.Z,
								v1.X,
								v1.Y,
								v1.Z,
								tostring(s.motor.surfNormal),
								table.concat(s.log, "\n          ")
							)
						end
					end
					prev = e
					airTicks = if s.motor.surfNormal or grounded then 0 else airTicks + 1
					if grounded then
						row.state = "posé au sol"
						break
					elseif (s.motor.cframe.Position - (j.at + off)):Dot(w2) > 0.6 * dist then
						row.state = "passe"
						break
					elseif airTicks > 16 then
						row.state = "décolle"
						break
					end
				end
				row.total = (e0 - mech(s.motor)) / k0 * 100
				row.exit = s.motor.velocity.Magnitude
			end)
			if not ok then
				row.state = "erreur " .. tostring(err)
			end
			states[row.state] = (states[row.state] or 0) + 1
			table.insert(rows, row)
		end
	end
	wm:Destroy()
	local worst, total, exits, clean, catches, seams, folds = {}, {}, {}, 0, 0, 0, 0
	for _, r in rows do
		table.insert(worst, r.worst)
		table.insert(total, r.total)
		table.insert(exits, r.exit)
		catches += r.mine
		if r.mine == 0 then
			clean += 1
		end
		if r.worst > 12 then
			seams += 1
		elseif r.worst > 1 then
			folds += 1
		end
	end
	table.sort(rows, function(a, b)
		return a.worst > b.worst
	end)
	local issues = {}
	for k, v in states do
		table.insert(issues, string.format("%s %d", k, v))
	end
	table.sort(issues)
	local lines = {
		string.format(
			"%s, %d studs/s, biais %d : %d passages, %d sans accroc, %d accrocs, pire tick %.2f %% (médiane) et %.1f %% (maximum),"
				.. " perte totale %.2f %% (médiane), sortie %.0f studs/s (médiane) ; %s",
			mapName,
			speed,
			skew,
			#rows,
			clean,
			catches,
			median(worst),
			if rows[1] then rows[1].worst else 0,
			median(total),
			median(exits),
			table.concat(issues, ", ")
		),
		string.format(
			"    passages : coutures (pire tick > 12 %%) %d, plis (1 à 12 %%) %d ; ticks : > 12 %% %d, 1 à 12 %% %d",
			seams,
			folds,
			seamTicks,
			foldTicks
		),
	}
	for i = 1, math.min(5, #rows) do
		local r = rows[i]
		table.insert(
			lines,
			string.format(
				"    pli %d (%.1f°) sens %d : pire tick %.1f %%, %d accroc(s), total %.1f %%, sortie %.0f, %s",
				r.ji,
				r.t,
				r.dir,
				r.worst,
				r.mine,
				r.total,
				r.exit,
				r.state
			)
		)
		if r.log then
			table.insert(lines, "        " .. r.log)
		end
	end
	return table.concat(lines, "\n"), { seams = seams, folds = folds, seamTicks = seamTicks, foldTicks = foldTicks }
end

-- Cette méthode permet de rejouer la reproduction du commentaire de #667 lorsqu'on mesure la crête et les coutures de
-- la première rampe : départ posé par rayon `startDist` studs au-dessus du creux `joint` (face a), vitesse `speed` le
-- long du rail vers le creux, touche de côté tenue vers la rampe (perpendiculaire à la vitesse horizontale, côté fixé
-- au départ), `ticks` ticks. Rend chaque perte de plus de 3 studs/s en un tick et chaque tick à l'état sol (pente lue).
function Probe.crest(mapName, joint, startDist, speed, ticks, trace)
	local wm, map = world(mapName)
	local off = map:GetAttribute("SourceOffset") or Vector3.zero
	local n, w = joint.na, joint.wa
	local target = joint.at + off + w * startDist
	local ray = wm:Raycast(target + n * 8, -n * 16)
	if not ray then
		wm:Destroy()
		return "pas de face au départ"
	end
	local hn = ray.Normal
	local sup = 0.95 * (math.abs(hn.X) + math.abs(hn.Z)) + 2.4 * math.abs(hn.Y)
	local heading = (-w - hn * (-w):Dot(hn)).Unit
	local s = surfer(wm, ray.Position + hn * (sup + 0.02), heading * speed, true)
	if trace then
		traceContacts(s, wm)
	end
	-- côté de la touche : celui qui pousse vers la face de départ (vers l'intérieur de la rampe)
	local flatIn = Vector3.new(-hn.X, 0, -hn.Z).Unit
	local h0 = Vector3.new(heading.X, 0, heading.Z).Unit
	local side = if Vector3.new(-h0.Z, 0, h0.X):Dot(flatIn) >= 0 then 1 else -1
	-- Cette méthode permet de tenir la touche de côté vers la rampe lorsqu'un tick demande l'intention du joueur
	-- (perpendiculaire à la vitesse horizontale).
	local function holdSide(st)
		local v = st.motor.velocity
		local h = Vector3.new(v.X, 0, v.Z)
		if h.Magnitude < 1e-3 then
			return Vector3.zero, 0
		end
		h = h.Unit
		return Vector3.new(-h.Z, 0, h.X) * side, Config.RUN_SPEED
	end
	local lines = {
		string.format(
			"%s : creux (%.0f, %.0f, %.0f), départ %d studs au-dessus, %d studs/s, touche de côté tenue, %d ticks",
			mapName,
			joint.at.X,
			joint.at.Y,
			joint.at.Z,
			startDist,
			speed,
			ticks
		),
	}
	local drops, groundTicks = 0, 0
	-- Cette méthode permet de nommer l'état du joueur (sol, surf, air) lorsqu'on relève une perte de vitesse.
	local function state(m, grounded)
		return if grounded then "sol" elseif m.surfNormal then "surf" else "air"
	end
	local prevState = "surf"
	for i = 1, ticks do
		if i % 16 == 0 then
			task.wait()
		end
		local m = s.motor
		local v0 = m.velocity.Magnitude
		if s.log then
			table.clear(s.log)
		end
		local _, grounded, gnd = tick(s, holdSide, {})
		local v1 = m.velocity.Magnitude
		local st = state(m, grounded)
		local p = m.cframe.Position - off
		if v0 - v1 > 3 then
			drops += 1
			table.insert(
				lines,
				string.format(
					"  tick %d : %.0f → %.0f (%.1f) en (%.1f, %.1f, %.1f), %s → %s",
					i,
					v0,
					v1,
					v1 - v0,
					p.X,
					p.Y,
					p.Z,
					prevState,
					st
				)
			)
			if s.log and #s.log > 0 then
				table.insert(lines, "      " .. table.concat(s.log, "\n      "))
			end
		end
		if grounded then
			groundTicks += 1
			table.insert(
				lines,
				string.format(
					"  tick %d : SOL en (%.1f, %.1f, %.1f), pente %.0f°, normale (%.2f, %.2f, %.2f), vitesse %.0f",
					i,
					p.X,
					p.Y,
					p.Z,
					gnd.slopeAngle,
					gnd.normal.X,
					gnd.normal.Y,
					gnd.normal.Z,
					v1
				)
			)
		end
		prevState = st
	end
	local fin = s.motor.cframe.Position - off
	table.insert(
		lines,
		string.format(
			"  bilan : %d pertes de plus de 3 studs/s, %d ticks au sol, fin en (%.0f, %.0f, %.0f) à %.0f studs/s",
			drops,
			groundTicks,
			fin.X,
			fin.Y,
			fin.Z,
			s.motor.velocity.Magnitude
		)
	)
	wm:Destroy()
	return table.concat(lines, "\n"), { drops = drops, groundTicks = groundTicks }
end

return Probe
