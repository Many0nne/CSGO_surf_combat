-- Clip de la partie de bout en bout côté serveur : une manche simulée (positions, tirs, armes, kills, caméra du client),
-- puis le clip rendu à la fin. Kills annoncés (légende) = kills rejoués, quelle que soit la longueur de la chaîne.
return function(T, Loader)
	-- Cette méthode permet de créer une fausse Instance (nom, parent, enfants) lorsque le service range des apparences.
	local function newInstance(class: string)
		local self = { ClassName = class, Name = class, Archivable = true }
		local children = {}
		local parent = nil
		local proxy
		local methods = {
			FindFirstChild = function(_, name)
				for _, child in children do
					if child.Name == name then
						return child
					end
				end
				return nil
			end,
			FindFirstChildOfClass = function()
				return nil
			end,
			GetDescendants = function()
				return {}
			end,
			IsA = function(_, name)
				return name == class or (name == "BasePart" and class == "Part")
			end,
			Clone = function()
				return newInstance(class)
			end,
			ClearAllChildren = function()
				for _, child in table.clone(children) do
					child:Destroy()
				end
			end,
			Destroy = function()
				proxy.Parent = nil
			end,
		}
		proxy = setmetatable({}, {
			__index = function(_, key)
				if key == "Parent" then
					return parent
				elseif key == "children" then
					return children
				end
				return methods[key] or self[key]
			end,
			__newindex = function(_, key, value)
				if key ~= "Parent" then
					self[key] = value
					return
				end
				if parent and parent.children then
					table.remove(parent.children, table.find(parent.children, proxy) or #parent.children + 1)
				end
				parent = value
				if parent and parent.children then
					table.insert(parent.children, proxy)
				end
			end,
		})
		return proxy
	end

	-- Cette méthode permet de monter HighlightService avec une horloge, des remotes et un ordonnanceur simulés lorsqu'un
	-- test joue une manche ; `human` : le tireur est un joueur dont le client répond aux demandes de caméra.
	-- `lie` : il ment sur sa visée ; `glitch(t)` : décalage (studs) de sa caméra à l'instant t ; `dead(t)` : il est mort.
	local function setup(options: {
		human: boolean?,
		lie: boolean?,
		glitch: ((number) -> number)?,
		dead: ((number) -> boolean)?,
	})
		local now = 1000
		local queue = {}
		local work = 0
		-- Cette méthode permet de programmer un thread ou une fonction lorsque le code simulé attend.
		local function at(when: number, target: any, ...)
			table.insert(queue, { t = when, target = target, args = table.pack(...) })
		end
		-- Cette méthode permet de lancer une fonction dans sa coroutine lorsqu'elle peut céder la main (task.wait).
		local function run(target: any, ...)
			local thread = if type(target) == "thread" then target else coroutine.create(target)
			local ok, err = coroutine.resume(thread, ...)
			if not ok then
				error(err, 0)
			end
		end
		local fakeTask = {
			spawn = run,
			delay = function(seconds, fn, ...)
				at(now + seconds, fn, ...)
			end,
			wait = function()
				at(now + 1 / 60, coroutine.running())
				coroutine.yield()
			end,
		}
		local signal = {
			Connect = function() end,
		}
		local players = { PlayerRemoving = signal }
		local loader = Loader.new({
			Players = players,
			RunService = {
				IsStudio = function()
					return false
				end,
				IsServer = function()
					return true
				end,
			},
			ServerStorage = newInstance("ServerStorage"),
			Stats = {},
		}, {
			task = fakeTask,
			workspace = {
				GetServerTimeNow = function()
					return now
				end,
			},
			-- Chaque lecture avance un peu : le figeage cède la main comme en jeu
			os = {
				clock = function()
					work += 0.0002
					return now + work
				end,
			},
			Instance = { new = newInstance },
			script = { Parent = nil },
		})
		loader.globals.script.Parent = loader.game:GetService("ServerScriptService").Server
		local reports = {}
		loader.cache["src/server/CheatLog.luau"] = {
			Category = { AIM = "Aim", REMOTE_ARGS = "RemoteArgs" },
			Severity = { LOW = 1 },
			report = function(_, category, _, detail)
				table.insert(reports, category .. " : " .. detail)
			end,
			admit = function()
				return true
			end,
		}
		local R = loader:require("src/shared/HighlightClipRules")
		local H = loader:require("src/server/HighlightRules")
		local Participants = loader:require("src/server/Participants")
		local Service = loader:require("src/server/HighlightService")

		local world = newInstance("Workspace")
		-- Cette méthode permet de créer le personnage d'un participant lorsqu'il apparaît.
		local function character(position: Vector3)
			local char = newInstance("Model")
			local root = newInstance("Part")
			root.Name = "HumanoidRootPart"
			root.Position = position
			root.Parent = char
			char.Parent = world
			return char
		end

		local active = true
		local ring = R.newCameraRing()
		local requests = {}
		local onServer = nil
		local player: any = { UserId = 7, Name = "Alice", Parent = players }
		local remote = {
			Name = "HighlightPov",
			OnServerEvent = {
				Connect = function(_, fn)
					onServer = fn
				end,
			},
			FireClient = function(_, _, id, bounds)
				local windows = {}
				for i = 1, #bounds - 1, 2 do
					table.insert(windows, { start = bounds[i], stop = bounds[i + 1] })
				end
				-- Réponse du client 0,1 s plus tard, comme HighlightRecorder
				at(now + 0.1, function()
					local text = R.encodeSeries(R.cameraWindows(ring, windows), R.CAMERA_SCALES)
					table.insert(requests, { bytes = #text, windows = windows })
					onServer(player, id, text)
				end)
			end,
		}
		Service.init({
			enabled = true,
			povRemote = remote,
			isActive = function()
				return active
			end,
			toolOf = function()
				return { Name = "AWP" }
			end,
			skinOf = function()
				return nil
			end,
			isAirborne = function()
				return false
			end,
		} :: any)

		local killer = if options.human then Participants.fromPlayer(player) else Participants.addBot("Tueur")
		local killerChar = character(Vector3.zero)
		if options.human then
			player.Character = killerChar
		else
			Participants.setCharacter(killer, killerChar)
		end
		Service.track(killer, killerChar)
		local victims = {}
		for i = 1, 4 do
			local bot = Participants.addBot("Cible" .. i)
			local char = character(Vector3.new(50, 0, i * 10))
			Participants.setCharacter(bot, char)
			Service.track(bot, char)
			table.insert(victims, bot)
		end

		local env = { R = R, H = H, Service = Service, requests = requests, reports = reports, killer = killer }
		-- Cette méthode permet de faire avancer la manche jusqu'à l'instant `t` lorsqu'un test attend : positions relayées
		-- à 20 Hz, caméra du client à 30 Hz, délais arrivés à terme.
		function env.advance(t: number)
			while now < t - 1e-9 do
				now = math.min(now + 1 / 60, t)
				local x = (now - 1000) * 40
				local dead = options.dead ~= nil and options.dead(now)
				if active then
					if not dead then
						Service.recordPosition(killerChar, Vector3.new(x, 0, 0), 0, now)
					end
					for i, victim in victims do
						Service.recordPosition(
							(victim :: any).character,
							Vector3.new(x + 50, 0, i * 10 + math.sin(now) * 5),
							1,
							now
						)
					end
				end
				if options.human and not dead and R.cameraDue(ring, now) then
					local shift = if options.glitch then options.glitch(now) else 0
					R.pushCamera(ring, now, x, shift, 0, 2.1, if options.lie then 90 else 0, 0, 0, 40)
				end
				local due = {}
				for i = #queue, 1, -1 do
					if queue[i].t <= now then
						table.insert(due, 1, table.remove(queue, i))
					end
				end
				for _, item in due do
					run(item.target, table.unpack(item.args, 1, item.args.n))
				end
			end
		end
		-- Cette méthode permet de tuer la victime suivante d'un tir (devant le tireur) lorsqu'un test enchaîne les kills.
		local count = 0
		function env.kill()
			count += 1
			local victim = victims[(count - 1) % #victims + 1]
			Service.noteShot(killer, Vector3.new(0, 0, -1), now, true)
			Service.onDeath(victim, (victim :: any).character)
			Service.onKill(victim, killer, { weapon = "AWP", headshot = true, at = now + work })
		end
		-- Cette méthode permet de jouer une chaîne de `n` kills espacés de `gap(i)` s lorsqu'un test en a besoin.
		function env.chain(n: number, gap: (number) -> number)
			for i = 1, n do
				env.kill()
				if i < n then
					env.advance(now + gap(i))
				end
			end
		end
		-- Cette méthode permet de lire l'horloge simulée lorsqu'un test programme la suite.
		function env.now()
			return now
		end
		-- Cette méthode permet de finir la manche et de rendre le clip lorsque les kills sont joués.
		function env.finish()
			active = false
			return Service.take()
		end
		return env
	end

	-- Cette méthode permet de vérifier qu'un clip montre exactement `n` kills, chacun avec sa victime présente et un tir,
	-- lorsqu'il est rendu.
	local function expectKills(env: any, clip: any, n: number)
		local R = env.R
		T.expect(R.readClip(clip) ~= nil, "clip lisible par le client")
		T.expectEqual(#clip.kills, n, "kills annoncés")
		local ranges = R.rowRanges(clip.segments, R.ACTOR_HZ)
		local tracks = {}
		for _, actor in clip.actors do
			tracks[actor.id] = R.decodeSeries(actor.track, R.ACTOR_SCALES, R.ACTOR_HZ * (R.MAX_DURATION + 2))
		end
		local previous = -1
		for i, kill in clip.kills do
			T.expect(kill.t > previous, "kills dans l'ordre")
			previous = kill.t
			local index = R.segmentAt(clip.segments, kill.t)
			local segment = clip.segments[index]
			T.expect(kill.t - segment.at >= 0.7, "approche avant le kill " .. i .. " : " .. kill.t - segment.at)
			T.expect(segment.at + segment.duration - kill.t >= 0.4, "suite du kill " .. i)
			local out = {}
			T.expect(
				R.sampleRows(tracks[kill.victimId], R.ACTOR_HZ, kill.t - segment.at, out, 4, ranges[index]),
				"victime présente au kill " .. i
			)
			local fired = false
			for _, shot in clip.shots do
				fired = fired or (shot.id == clip.killerId and math.abs(shot.t - kill.t) < 1e-3)
			end
			T.expect(fired, "tir du kill " .. i)
		end
		local pov = R.decodeSeries(clip.pov, R.POV_SCALES, R.POV_HZ * (R.MAX_DURATION + 2))
		local total = 0
		for _, range in R.rowRanges(clip.segments, R.POV_HZ) do
			total += range.count
		end
		T.expectEqual(#pov, total, "une ligne de caméra par image du montage")
	end

	T.describe("HighlightService : kills annoncés = kills rejoués", function()
		for _, n in { 1, 2, 6, 13 } do
			for _, human in { true, false } do
				local who = if human then "joueur" else "bot"
				T.it(string.format("chaîne de %d kill(s), tireur %s", n, who), function()
					local env = setup({ human = human })
					env.advance(1010)
					env.chain(n, function(i)
						return 2.6 + (i % 3) * 0.6
					end)
					env.advance(env.now() + 3)
					local clip = env.finish()
					expectKills(env, clip, n)
					T.expectEqual(clip.degraded, not human, "caméra du client gardée sur toute la chaîne")
					T.expectEqual(#clip.segments, n, "une coupe entre deux kills")
					T.expectEqual(#env.reports, 0)
				end)
			end
		end

		T.it("un kill seul garde 3 s avant et 1 s après, sans coupe", function()
			local env = setup({ human = true })
			env.advance(1010)
			env.kill()
			env.advance(1013)
			local clip = env.finish()
			T.expectEqual(clip.duration, 4)
			T.expectEqual(#clip.segments, 1)
			T.expectNear(clip.kills[1].t, 3, 1e-6)
		end)

		T.it("au-delà de MAX_KILLS, le clip annonce et montre les derniers", function()
			local env = setup({ human = true })
			env.advance(1010)
			env.chain(env.H.MAX_KILLS + 4, function()
				return 3.9
			end)
			env.advance(env.now() + 3)
			local clip = env.finish()
			expectKills(env, clip, env.H.MAX_KILLS)
			T.expect(clip.duration <= env.R.MAX_DURATION)
			T.expectEqual(clip.degraded, false)
		end)
	end)

	T.describe("HighlightService : fin de manche pendant le figeage", function()
		for _, after in { 0, 0.4, 1.05 } do
			T.it(string.format("le dernier kill, %.2f s avant la fin, est dans le clip", after), function()
				local env = setup({ human = true })
				env.advance(1010)
				env.chain(6, function()
					return 3
				end)
				env.advance(env.now() + after)
				local clip = env.finish()
				expectKills(env, clip, 6)
				T.expectEqual(clip.degraded, true, "dernière partie vue depuis le serveur")
				-- Caméra déjà reçue gardée : hauteur des yeux du client (2,1) au premier kill
				local pov = env.R.decodeSeries(clip.pov, env.R.POV_SCALES, 2000)
				T.expectNear(pov[60][4], 2.1, 1e-6)
			end)
		end
	end)

	T.describe("HighlightService : caméra demandée au client", function()
		T.it("une chaîne qui s'allonge ne redemande que sa suite", function()
			local env = setup({ human = true })
			env.advance(1010)
			env.chain(13, function()
				return 3
			end)
			env.advance(env.now() + 3)
			T.expectEqual(#env.requests, 13)
			for i, request in env.requests do
				local seconds = 0
				for _, window in request.windows do
					seconds += window.stop - window.start
				end
				T.expect(seconds <= 4.01, string.format("demande %d : %.2f s", i, seconds))
				T.expect(request.bytes <= env.R.POV_MAX_BYTES)
			end
		end)

		T.it(
			"une brève correction réseau dans la suite d'une chaîne ne fait pas signaler un joueur honnête",
			function()
				-- 0,3 s à 12 studs du serveur juste avant le 3e kill (1016) : 14 % de la suite demandée, 5 % de la chaîne
				local env = setup({
					human = true,
					glitch = function(t)
						return if t > 1015.2 and t < 1015.5 then 12 else 0
					end,
				})
				env.advance(1010)
				env.chain(3, function()
					return 3
				end)
				env.advance(env.now() + 3)
				local clip = env.finish()
				expectKills(env, clip, 3)
				T.expectEqual(table.concat(env.reports, " ; "), "")
				T.expectEqual(clip.degraded, false)
			end
		)

		T.it("un tireur mort juste après son kill n'est pas signalé pour une réponse vide", function()
			-- 8 kills en 6,3 s, un seul figeage : 10,3 s demandées en deux fois, la 2e (0,3 s) tout entière après la mort
			local env = setup({
				human = true,
				dead = function(t)
					return t > 1016.8
				end,
			})
			env.advance(1010)
			env.chain(8, function()
				return 0.9
			end)
			env.advance(env.now() + 3)
			local clip = env.finish()
			T.expectEqual(#clip.kills, 8)
			T.expectEqual(#env.requests, 2)
			T.expectEqual(table.concat(env.reports, " ; "), "")
		end)

		T.it("une caméra décalée pendant toute la suite d'une chaîne reste refusée", function()
			local env = setup({
				human = true,
				glitch = function(t)
					return if t > 1014 then 12 else 0
				end,
			})
			env.advance(1010)
			env.chain(3, function()
				return 3
			end)
			env.advance(env.now() + 3)
			local clip = env.finish()
			expectKills(env, clip, 3)
			T.expectEqual(#env.reports, 1)
			T.expectEqual(clip.degraded, true)
		end)

		T.it(
			"une caméra qui ne regarde pas ses tirs est refusée, signalée une fois par demande, POV serveur",
			function()
				local env = setup({ human = true, lie = true })
				env.advance(1010)
				env.chain(3, function()
					return 3
				end)
				env.advance(env.now() + 3)
				local clip = env.finish()
				expectKills(env, clip, 3)
				T.expectEqual(clip.degraded, true)
				T.expectEqual(#env.reports, 3)
				local pov = env.R.decodeSeries(clip.pov, env.R.POV_SCALES, 2000)
				for _, row in pov do
					T.expectNear(row[4], env.R.DEFAULT_EYE, 0.01, "aucune ligne du client")
				end
			end
		)
	end)
end
