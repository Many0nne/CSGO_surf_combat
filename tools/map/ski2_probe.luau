--!nocheck
-- Mesures de Ski2 (#649, docs/maps.md « Ski2 ») : le mouvement du jeu (CharacterMotor, ticks de 64 Hz, boosts comme
-- BoostSystem) joué sur une copie de la map rangée dans un WorldModel, sans joueur ni playtest.
-- À coller dans execute_luau (MCP Studio, mode Edit, plugin Rojo connecté au worktree), suivi d'un appel, par ex. :
--   <ce fichier>  task.spawn(function() print(Probe.surf("Ski2", 8)) end)  -- surf par forme de brush (box, prism, shell)
--   <ce fichier>  task.spawn(function() print(Probe.boosts("Ski2")) end)   -- chaque boost : où l'on retombe
-- Les mesures cèdent la main à Studio entre deux essais (task.wait) : les lancer en tâche et lire le bilan par
-- get_console_output, jamais en `return` direct. Sur Ski2 (8 400 pièces), un tick coûte plusieurs dizaines de ms :
-- 40 essais par forme ont figé Studio plus de 25 min sans pause (03/12/2026). Rien n'est laissé dans la place : la
-- copie est détruite à la fin.

local RS = game:GetService("ReplicatedStorage")
-- Mouvement chargé depuis une copie fraîche de son dossier (le cache de require de Studio garderait sinon la version
-- d'un appel précédent, cf. huit_probe dans l'historique, #637).
local movementCopy = RS.Shared.movement:Clone()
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

-- Cette méthode permet de jouer un tick du mouvement avec l'intention donnée par `ctrl(s, grounded)` (direction,
-- vitesse voulue), puis les boosts de la map ; renvoie le boost déclenché (nom) et si le joueur est au sol.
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
	return fired, grounded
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
	local cf, size = map:GetBoundingBox()
	local rng = Random.new(649)
	local pts, tries = { box = {}, prism = {}, shell = {} }, 0
	local function full()
		return #pts.box >= perForm and #pts.prism >= perForm and #pts.shell >= perForm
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
			if nn.Y < Config.SURF_NORMAL_Y and nn.Y > Config.SURF_NORMAL_MIN and #pts[form] < perForm then
				local sup = 0.95 * (math.abs(nn.X) + math.abs(nn.Z)) + 2.4 * math.abs(nn.Y)
				local along = Vector3.yAxis:Cross(nn).Unit * (if rng:NextNumber() < 0.5 then 250 else -250)
				table.insert(pts[form], { pos = ray.Position + nn * (sup + 0.02), vel = along })
			end
		end
	end
	local lines = { string.format("%s : passages en surf (graine 649, 250 studs/s, appui vers la face, 3 s)", mapName) }
	for _, form in { "box", "prism", "shell" } do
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
										"    accroc (%.0f, %.0f, %.0f) %.0f → %.0f",
										pos.X,
										pos.Y,
										pos.Z,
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
	local wm, _, boosts = world(mapName)
	local lines = { string.format("%s : boosts (joueur lâché au centre du volume, sans appui)", mapName) }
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
			local pos = landed or (s.motor.cframe.Position - Vector3.new(0, 4.765, 0))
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

return Probe
