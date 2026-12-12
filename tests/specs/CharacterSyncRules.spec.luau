return function(T, Loader)
	local Rules = Loader.new():require("src/shared/CharacterSyncRules")
	local MovementConfig = Loader.new():require("src/shared/MovementConfig")

	T.describe("CharacterSyncRules.isWellFormed", function()
		T.it("accepte un Vector3 et un angle finis", function()
			T.expectEqual(Rules.isWellFormed(Vector3.new(1, 2, 3), 0.5), true)
		end)

		T.it("rejette une valeur forgée, infinie ou NaN", function()
			T.expectEqual(Rules.isWellFormed({ X = 1, Y = 2, Z = 3 }, 0), false)
			T.expectEqual(Rules.isWellFormed(Vector3.new(0 / 0, 0, 0), 0), false)
			T.expectEqual(Rules.isWellFormed(Vector3.new(math.huge, 0, 0), 0), false)
			T.expectEqual(Rules.isWellFormed(Vector3.new(0, 0, 0), "0"), false)
			T.expectEqual(Rules.isWellFormed(Vector3.new(0, 0, 0), 0 / 0), false)
		end)
	end)

	T.describe("CharacterSyncRules.tryMove (seau de distance, #172)", function()
		local maxSpeed = MovementConfig.MAX_SPEED_SERVER
		local cap = MovementConfig.MAX_DELTA_POS
		local interval = Rules.SEND_INTERVAL

		-- Cette méthode permet de rejouer une suite de paquets (heure d'arrivée serveur, position annoncée) lorsqu'un
		-- test simule un client : renvoie le nombre de refus et la dernière position acceptée (point de départ en 0).
		local function replay(packets: { { t: number, pos: Vector3 } }): (number, Vector3)
			local budget = Rules.newBudget(0)
			local lastPos = Vector3.zero
			local refused = 0
			for _, packet in packets do
				if Rules.tryMove(budget, lastPos, packet.pos, packet.t) then
					lastPos = packet.pos
				else
					refused += 1
				end
			end
			return refused, lastPos
		end

		-- Cette méthode permet de produire une gigue pseudo-aléatoire reproductible (0..1) lorsqu'un test décale
		-- l'arrivée des paquets.
		local seed = 12345
		local function noise(): number
			seed = (seed * 1103515245 + 12345) % 2147483648
			return seed / 2147483648
		end

		T.it("dérive la limite du serveur des plafonds du client (#212)", function()
			local fastest = math.sqrt(MovementConfig.MAX_HORIZONTAL_SPEED ^ 2 + MovementConfig.MAX_FALL_SPEED ^ 2)
			T.expect(maxSpeed >= fastest, "MAX_SPEED_SERVER couvre le plafond horizontal et la chute plafonnée")
			T.expect(maxSpeed <= fastest + 20, "sans élargir plus que la marge")
			T.expectNear(cap, maxSpeed * 0.25, 1e-6)
		end)

		T.it(
			"accepte 420 studs/s horizontaux et une chute à MAX_FALL_SPEED, gigue 80 ms, pendant 10 s (#212)",
			function()
				local h, fall = MovementConfig.MAX_HORIZONTAL_SPEED, MovementConfig.MAX_FALL_SPEED
				local packets = {}
				local arrival = 0
				for i = 1, 200 do
					local sentAt = i * interval
					arrival = math.max(arrival, sentAt + noise() * 0.08)
					-- Diagonale horizontale : le plafond porte sur la norme XZ, pas sur chaque axe
					local flat = Vector3.new(3, 0, 4).Unit * h * sentAt
					table.insert(packets, { t = arrival, pos = flat + Vector3.new(0, -fall * sentAt, 0) })
				end
				T.expectEqual((replay(packets)), 0)
			end
		)

		T.it("corrige un déplacement soutenu nettement au-dessus (650 studs/s horizontaux et chute à 420)", function()
			local packets = {}
			for i = 1, 40 do
				local sentAt = i * interval
				local pos = Vector3.new(650 * sentAt, -MovementConfig.MAX_FALL_SPEED * sentAt, 0)
				table.insert(packets, { t = sentAt, pos = pos })
			end
			T.expect((replay(packets)) > 0, "au moins un paquet refusé en 2 s")
		end)

		T.it("accepte 300 studs/s soutenus à 20 Hz pendant 10 s", function()
			local packets = {}
			for i = 1, 200 do
				table.insert(packets, { t = i * interval, pos = Vector3.new(maxSpeed * i * interval, 0, 0) })
			end
			T.expectEqual((replay(packets)), 0)
		end)

		T.it("accepte un surf à 220 studs/s qui descend, avec une gigue réseau jusqu'à 80 ms", function()
			local packets = {}
			local arrival = 0
			for i = 1, 400 do
				local sentAt = i * interval
				-- Arrivée retardée de 0 à 80 ms, jamais avant le paquet précédent (ordre conservé)
				arrival = math.max(arrival, sentAt + noise() * 0.08)
				local pos = Vector3.new(200 * sentAt, -90 * sentAt, 20 * sentAt)
				table.insert(packets, { t = arrival, pos = pos })
			end
			T.expectEqual((replay(packets)), 0)
		end)

		T.it("accepte des paquets groupés : 0,2 s de paquets arrivés d'un coup à 250 studs/s", function()
			local packets = {}
			for i = 1, 40 do
				local sentAt = i * interval
				-- Les paquets 10 à 13 restent bloqués et arrivent en même temps que le 14e
				local arrival = if i >= 10 and i <= 13 then 14 * interval else sentAt
				table.insert(packets, { t = arrival, pos = Vector3.new(250 * sentAt, 0, 0) })
			end
			T.expectEqual((replay(packets)), 0)
		end)

		T.it(
			"accepte une rafale légitime : 1 s à 40 Hz à 280 studs/s (paquets en double, débit de la garde)",
			function()
				local packets = {}
				for i = 1, 40 do
					local t = i * interval / 2
					table.insert(packets, { t = t, pos = Vector3.new(280 * t, 0, 0) })
				end
				T.expectEqual((replay(packets)), 0)
			end
		)

		T.it(
			"borne un tricheur à MAX_SPEED_SERVER, quel que soit son débit (ancienne faille : 400 à 800 studs/s)",
			function()
				for _, rate in { 20, 40 } do
					local budget = Rules.newBudget(0)
					local lastPos = Vector3.zero
					for i = 1, rate * 10 do
						-- Il annonce 20 studs par paquet (800 studs/s à 40 Hz) depuis sa dernière position acceptée
						local target = lastPos + Vector3.new(20, 0, 0)
						if Rules.tryMove(budget, lastPos, target, i / rate) then
							lastPos = target
						end
					end
					T.expect(
						lastPos.X <= maxSpeed * 10 + cap,
						string.format("%d Hz : %.0f studs en 10 s", rate, lastPos.X)
					)
				end
			end
		)

		T.it("refuse une téléportation après un silence, quelle que soit sa durée", function()
			for _, silence in { 1, 5, 60 } do
				local budget = Rules.newBudget(0)
				local jump = Vector3.new(maxSpeed * silence, 0, 0)
				T.expectEqual(Rules.tryMove(budget, Vector3.zero, jump, silence), false, silence .. " s de silence")
			end
		end)

		T.it("plafonne le budget après un silence à MAX_DELTA_POS + MAX_SPEED_SERVER × MAX_SILENCE", function()
			local limit = cap + maxSpeed * MovementConfig.MAX_SILENCE
			T.expectEqual(Rules.tryMove(Rules.newBudget(0), Vector3.zero, Vector3.new(limit - 0.1, 0, 0), 10), true)
			T.expectEqual(Rules.tryMove(Rules.newBudget(0), Vector3.zero, Vector3.new(limit + 0.1, 0, 0), 10), false)
		end)

		T.it("n'accumule rien pendant une suite de refus (l'ancienne règle finissait par accepter)", function()
			local budget = Rules.newBudget(0)
			local far = Vector3.new(300, 0, 0)
			for i = 1, 100 do
				T.expectEqual(Rules.tryMove(budget, Vector3.zero, far, i * interval), false, "paquet " .. i)
			end
		end)

		T.it("garde au plus MAX_DELTA_POS de côté après une longue immobilité", function()
			local budget = Rules.newBudget(0)
			for i = 1, 100 do
				Rules.tryMove(budget, Vector3.zero, Vector3.zero, i * interval)
			end
			T.expectEqual(budget.stored, cap)
		end)

		T.it("laisse repartir un client corrigé : arrêté à la position acceptée, il reprend sans refus", function()
			local budget = Rules.newBudget(0)
			local accepted = Vector3.new(100, 0, 0)
			local lastPos = accepted
			-- Paquet refusé à t = 1 (téléport), correction appliquée après un aller-retour de 0,3 s, puis le client
			-- repart à l'arrêt depuis la position acceptée : course à 30 studs/s, chute libre (gravité 110).
			T.expectEqual(Rules.tryMove(budget, lastPos, Vector3.new(900, 0, 0), 1), false)
			for i = 1, 40 do
				local dt = i * interval
				local pos = accepted + Vector3.new(30 * dt, -55 * dt * dt, 0)
				T.expectEqual(Rules.tryMove(budget, lastPos, pos, 1.3 + dt), true, "paquet " .. i)
				lastPos = pos
			end
		end)
	end)

	T.describe("CharacterSyncRules.acceptsCorrection", function()
		local char = Instance.new("Model")

		T.it("applique une correction plus récente pour le personnage local", function()
			T.expectEqual(Rules.acceptsCorrection(char, Vector3.zero, 2, char, 1), true)
		end)

		T.it("ignore un numéro déjà appliqué, un ancien personnage ou une valeur invalide", function()
			T.expectEqual(Rules.acceptsCorrection(char, Vector3.zero, 1, char, 1), false, "renvoi déjà appliqué")
			T.expectEqual(Rules.acceptsCorrection(Instance.new("Model"), Vector3.zero, 2, char, 1), false, "mort")
			T.expectEqual(Rules.acceptsCorrection(char, Vector3.zero, 2, nil, 1), false, "pas de mouvement local")
			T.expectEqual(Rules.acceptsCorrection(char, "pos", 2, char, 1), false)
			T.expectEqual(Rules.acceptsCorrection(char, Vector3.zero, nil, char, 1), false)
		end)
	end)

	T.describe("CharacterSyncRules.awaitsAck", function()
		T.it("n'ignore rien sans correction en attente", function()
			T.expectEqual(Rules.awaitsAck(0, 0), false)
		end)

		T.it("ignore les paquets envoyés avant d'avoir appliqué la correction, pas les suivants", function()
			T.expectEqual(Rules.awaitsAck(3, 2), true)
			T.expectEqual(Rules.awaitsAck(3, 3), false)
			T.expectEqual(Rules.awaitsAck(3, 7), false, "un numéro forgé ne fait que reprendre la validation")
		end)

		T.it("ignore encore un paquet ancien arrivé après l'accusé (paquets non fiables en désordre)", function()
			-- Le paquet portant l'accusé 3 est arrivé ; un paquet parti avant la correction (accusé 2) arrive ensuite
			T.expectEqual(Rules.awaitsAck(3, 3), false)
			T.expectEqual(Rules.awaitsAck(3, 2), true)
		end)
	end)

	T.describe("CharacterSyncRules.yawOf", function()
		T.it("retrouve l'angle d'une rotation autour de Y", function()
			for _, angle in { 0, 0.7, -2.5, math.pi / 2 } do
				T.expectNear(Rules.yawOf(CFrame.Angles(0, angle, 0).LookVector), angle, 1e-5)
			end
		end)
	end)

	T.describe("CharacterSyncRules.push", function()
		T.it("ignore un paquet en retard et borne la taille du tampon", function()
			local buffer = {}
			Rules.push(buffer, { t = 1, pos = Vector3.zero, yaw = 0 })
			Rules.push(buffer, { t = 0.5, pos = Vector3.one, yaw = 0 })
			T.expectEqual(#buffer, 1)
			for i = 2, Rules.BUFFER_SIZE + 5 do
				Rules.push(buffer, { t = i, pos = Vector3.zero, yaw = 0 })
			end
			T.expectEqual(#buffer, Rules.BUFFER_SIZE)
			T.expectEqual(buffer[#buffer].t, Rules.BUFFER_SIZE + 5)
		end)
	end)

	T.describe("CharacterSyncRules.sample", function()
		local buffer = {
			{ t = 1, pos = Vector3.new(0, 0, 0), yaw = 0 },
			{ t = 2, pos = Vector3.new(10, 0, 0), yaw = 1 },
		}

		T.it("interpole entre les deux paquets qui encadrent l'instant", function()
			local pos, yaw = Rules.sample(buffer, 1.25)
			T.expectNear(pos.X, 2.5, 1e-5)
			T.expectNear(yaw, 0.25, 1e-5)
		end)

		T.it("reste sur les extrémités sans extrapoler", function()
			T.expectNear(Rules.sample(buffer, 0).X, 0, 1e-5)
			T.expectNear(Rules.sample(buffer, 5).X, 10, 1e-5)
		end)

		T.it("tourne par le plus court chemin au passage de ±π", function()
			local wrap = {
				{ t = 0, pos = Vector3.zero, yaw = math.pi - 0.1 },
				{ t = 1, pos = Vector3.zero, yaw = -math.pi + 0.1 },
			}
			local _, yaw = Rules.sample(wrap, 0.5)
			T.expectNear(math.abs(yaw), math.pi, 1e-5)
		end)

		T.it("ne renvoie rien sans paquet", function()
			T.expectEqual(Rules.sample({}, 1), nil)
		end)
	end)
	T.describe("CharacterSyncRules.batchSize (paquet groupé des bots, #607)", function()
		local v = Vector3.new(1, 2, 3)
		T.it("compte les entrées de listes de même longueur", function()
			T.expectEqual(Rules.batchSize({ "a", "b" }, { v, v }, { 0, 1 }, 10), 2)
			T.expectEqual(Rules.batchSize({}, {}, {}, 10), 0)
		end)

		T.it("refuse des listes de longueurs différentes ou un horodatage absent", function()
			T.expectEqual(Rules.batchSize({ "a", "b" }, { v }, { 0, 1 }, 10), 0)
			T.expectEqual(Rules.batchSize({ "a" }, { v, v }, { 0 }, 10), 0)
			T.expectEqual(Rules.batchSize({ "a" }, { v }, { 0 }, nil), 0)
			T.expectEqual(Rules.batchSize("a", v, 0, 10), 0)
		end)

		T.it("garde les autres entrées quand un personnage arrive à nil (pas encore répliqué)", function()
			T.expectEqual(Rules.batchSize({ nil, "b", "c" }, { v, v, v }, { 0, 1, 2 }, 10), 3)
		end)

		T.it("refuse un paquet de plus de BOT_BATCH_MAX entrées", function()
			local chars, positions, yaws = {}, {}, {}
			for i = 1, Rules.BOT_BATCH_MAX + 1 do
				chars[i], positions[i], yaws[i] = i, v, 0
			end
			T.expectEqual(Rules.batchSize(chars, positions, yaws, 1), 0)
			chars[#chars], positions[#positions], yaws[#yaws] = nil, nil, nil
			T.expectEqual(Rules.batchSize(chars, positions, yaws, 1), Rules.BOT_BATCH_MAX)
		end)
	end)
	T.describe("CharacterSyncRules.tryMove et préréglages de mouvement (#643)", function()
		local Presets = Loader.new():require("src/shared/MovementPresets")

		-- Cette méthode permet de compter les refus d'un joueur qui chute à `fall` en allant à 420 studs/s horizontaux
		-- (10 s, gigue de 80 ms reproductible) devant le seau donné.
		local function refusals(limits, fall: number): number
			local budget = Rules.newBudget(0, limits)
			local lastPos, refused, arrival, seed = Vector3.zero, 0, 0, 77
			for i = 1, 200 do
				local sentAt = i * Rules.SEND_INTERVAL
				seed = (seed * 1103515245 + 12345) % 2147483648
				arrival = math.max(arrival, sentAt + seed / 2147483648 * 0.08)
				local pos = Vector3.new(MovementConfig.MAX_HORIZONTAL_SPEED * sentAt, -fall * sentAt, 0)
				if Rules.tryMove(budget, lastPos, pos, arrival) then
					lastPos = pos
				else
					refused += 1
				end
			end
			return refused
		end

		T.it(
			"couvre la chute la plus rapide de chaque préréglage, pour tous et pour le joueur qui bascule",
			function()
				for _, name in Presets.NAMES do
					local fall = (Presets.values(name) :: any).MAX_FALL_SPEED
					T.expectEqual(refusals(Presets.playerLimits(true), fall), 0, name .. ", joueur qui bascule")
				end
				local default = (Presets.values(Presets.DEFAULT) :: any).MAX_FALL_SPEED
				T.expectEqual(refusals(nil, default), 0, "préréglage par défaut, tout joueur")
				T.expectEqual(Presets.GUARD.MAX_SPEED_SERVER, 604)
			end
		)
	end)

	T.describe("CharacterSyncRules.isFromPreviousCharacter", function()
		local spawn = Vector3.new(100, 84, 0)
		local tutorial = Vector3.new(-3000, 600, 37000)

		T.it("ignore un paquet de l'îlot du tutoriel juste après l'apparition dans la map (#702)", function()
			T.expectEqual(Rules.isFromPreviousCharacter(false, 0.1, spawn, tutorial), true)
		end)

		T.it("juge un paquet proche du point d'apparition", function()
			T.expectEqual(Rules.isFromPreviousCharacter(false, 0.1, spawn, spawn + Vector3.new(3, 0, 2)), false)
		end)

		T.it("juge tout paquet une fois un paquet accepté ou la fenêtre passée (pas de blocage sans fin)", function()
			T.expectEqual(Rules.isFromPreviousCharacter(true, 0.1, spawn, tutorial), false)
			T.expectEqual(Rules.isFromPreviousCharacter(false, Rules.SPAWN_GRACE + 0.1, spawn, tutorial), false)
		end)
	end)
end
