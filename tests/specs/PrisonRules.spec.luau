-- Prison (#743) : décompte lancé par le premier prisonnier, pas relancé par les suivants, ouverture au bout de
-- COUNTDOWN, fermeture OPEN_TIME plus tard, nouveau décompte si quelqu'un est resté, prison vide ; arrivées, cellule.
return function(T, Loader)
	local PrisonRules = Loader.new():require("src/shared/PrisonRules")
	local State, Event = PrisonRules.State, PrisonRules.Event
	local COUNTDOWN, OPEN_TIME = PrisonRules.COUNTDOWN, PrisonRules.OPEN_TIME

	-- Cette méthode permet de faire tourner la machine de `from` à `to` (pas de TICK) avec un nombre d'occupants donné par
	-- `occupants(t)` lorsqu'un test simule la boucle du serveur ; renvoie les événements et leur heure.
	local function run(machine, from, to, occupants)
		local events = {}
		local t = from
		while t <= to + 1e-9 do
			local event = PrisonRules.step(machine, t, occupants(t))
			if event then
				table.insert(events, { event = event, t = t })
			end
			t += PrisonRules.TICK
		end
		return events
	end

	T.describe("PrisonRules.step", function()
		T.it("reste fermée et vide sans prisonnier", function()
			local m = PrisonRules.new()
			T.expectEqual(#run(m, 0, 30, function()
				return 0
			end), 0)
			T.expectEqual(m.state, State.IDLE)
		end)

		T.it("lance le décompte au premier prisonnier et s'ouvre COUNTDOWN plus tard", function()
			local m = PrisonRules.new()
			local events = run(m, 0, 12, function(t)
				return if t >= 1 - 1e-9 then 1 else 0
			end)
			T.expectEqual(events[1].event, Event.COUNT)
			T.expectNear(events[1].t, 1, 1e-6)
			T.expectEqual(events[2].event, Event.OPEN)
			T.expectNear(events[2].t - events[1].t, COUNTDOWN, PrisonRules.TICK)
			T.expectEqual(m.state, State.OPEN)
		end)

		T.it("ne relance pas le décompte quand d'autres arrivent pendant (ils sortent avec le groupe)", function()
			local m = PrisonRules.new()
			local events = run(m, 0, 11, function(t)
				return if t >= 7 then 3 elseif t >= 4 then 2 else 1
			end)
			T.expectEqual(events[1].event, Event.COUNT)
			T.expectEqual(events[2].event, Event.OPEN)
			T.expectNear(events[2].t, COUNTDOWN, PrisonRules.TICK)
			T.expectEqual(#events, 2)
		end)

		T.it("se referme OPEN_TIME après l'ouverture, vide : fermée sans décompte", function()
			local m = PrisonRules.new()
			local events = run(m, 0, 20, function(t)
				-- tout le monde sort une seconde après l'ouverture
				return if t < COUNTDOWN + 1 then 1 else 0
			end)
			T.expectEqual(events[2].event, Event.OPEN)
			T.expectEqual(events[3].event, Event.CLOSE)
			T.expectNear(events[3].t - events[2].t, OPEN_TIME, PrisonRules.TICK)
			T.expectEqual(m.state, State.IDLE)
			T.expectEqual(#events, 3)
		end)

		T.it("relance un décompte complet si quelqu'un est encore dedans à la fermeture", function()
			local m = PrisonRules.new()
			local events = run(m, 0, 30, function()
				return 1
			end)
			T.expectEqual(events[3].event, Event.RECOUNT)
			T.expectEqual(events[4].event, Event.OPEN)
			T.expectNear(events[4].t - events[3].t, COUNTDOWN, PrisonRules.TICK)
		end)

		T.it("annule le décompte si la prison se vide (prisonnier tué), le suivant en relance un entier", function()
			local m = PrisonRules.new()
			local events = run(m, 0, 20, function(t)
				return if t < 5 or t >= 8 then 1 else 0
			end)
			T.expectEqual(events[2].event, Event.CANCEL)
			T.expectEqual(events[3].event, Event.COUNT)
			T.expectNear(events[3].t, 8, PrisonRules.TICK)
			T.expectEqual(events[4].event, Event.OPEN)
			T.expectNear(events[4].t, 8 + COUNTDOWN, PrisonRules.TICK)
		end)

		T.it(
			"ouvre même si le dernier entré vient d'arriver (le décompte ne repart pas à chaque entrée)",
			function()
				local m = PrisonRules.new()
				PrisonRules.step(m, 0, 1)
				PrisonRules.step(m, 9.95, 2)
				T.expectEqual(PrisonRules.step(m, COUNTDOWN, 2), Event.OPEN)
			end
		)
	end)

	T.describe("PrisonRules : décompte affiché, arrivées, cellule", function()
		T.it("affiche les secondes arrondies au-dessus, jamais sous 0", function()
			T.expectEqual(PrisonRules.secondsLeft(10, 0), 10)
			T.expectEqual(PrisonRules.secondsLeft(10, 0.1), 10)
			T.expectEqual(PrisonRules.secondsLeft(10, 9.99), 1)
			T.expectEqual(PrisonRules.secondsLeft(10, 10), 0)
			T.expectEqual(PrisonRules.secondsLeft(10, 12), 0)
		end)

		T.it("envoie un nouveau prisonnier au point le plus loin des autres", function()
			local points = { Vector3.new(0, 0, 0), Vector3.new(10, 0, 0), Vector3.new(20, 0, 0) }
			T.expectEqual(PrisonRules.pickArrival(points, {}), 1)
			T.expectEqual(PrisonRules.pickArrival(points, { Vector3.new(1, 5, 0) }), 3)
			T.expectEqual(PrisonRules.pickArrival(points, { Vector3.new(0, 0, 0), Vector3.new(20, 0, 0) }), 2)
			T.expectEqual(PrisonRules.pickArrival({}, {}), nil)
		end)

		T.it("dit si une racine est dans la cellule (boîte orientée)", function()
			local cf, size = CFrame.new(0, 10, 0), Vector3.new(80, 25, 38)
			T.expect(PrisonRules.inCell(cf, size, Vector3.new(30, 5, -15)), "dedans")
			T.expect(not PrisonRules.inCell(cf, size, Vector3.new(41, 10, 0)), "dehors à l'est")
			T.expect(not PrisonRules.inCell(cf, size, Vector3.new(0, -5, 0)), "sous le sol")
		end)

		T.it("étale la vague d'escamotage sur ANIM_STAGGER", function()
			T.expectEqual(PrisonRules.animDelay(0), 0)
			T.expectNear(PrisonRules.animDelay(1), PrisonRules.ANIM_STAGGER, 1e-9)
			T.expectNear(PrisonRules.animDelay(2), PrisonRules.ANIM_STAGGER, 1e-9)
		end)

		T.it("ne trouve pas de prison dans une map qui n'en a pas (mort par chute gardée)", function()
			local map = Instance.new("Model")
			local geometry = Instance.new("Folder")
			geometry.Name = "Geometry"
			geometry.Parent = map
			T.expectEqual(PrisonRules.find(map), nil)
			local prison = Instance.new("Folder")
			prison.Name = PrisonRules.FOLDER
			prison.Parent = geometry
			T.expectEqual(PrisonRules.find(map), prison)
		end)
	end)
end
