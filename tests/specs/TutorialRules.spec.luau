return function(T, Loader)
	local TutorialRules = Loader.new():require("src/shared/TutorialRules")
	local TICK = 1 / 64

	-- Cette méthode permet de jouer une suite de ticks identiques lorsqu'un test décrit un geste ; renvoie true si
	-- l'étape a été réussie pendant ces ticks.
	local function run(p, count: number, sample): boolean
		local ok = false
		for _ = 1, count do
			local s = table.clone(sample)
			s.dt = s.dt or TICK
			ok = TutorialRules.tick(p, s) or ok
		end
		return ok
	end

	-- Cette méthode permet de jouer un saut : ground ticks au sol, puis air ticks en l'air, à la vitesse speed.
	local function hop(p, ground: number, air: number, speed: number): boolean
		local a = run(p, ground, { onGround = true, surfing = false, speed = speed, inGoal = false })
		local b = run(p, air, { onGround = false, surfing = false, speed = speed, inGoal = false })
		return a or b
	end

	T.describe("TutorialRules bhop", function()
		T.it("réussit après BHOP_CHAIN sauts enchaînés Espace tenu (un tick au sol entre deux)", function()
			local p = TutorialRules.newProgress("bhop")
			-- Départ arrêté : course, puis premier saut
			T.expectEqual(hop(p, 30, 48, 30), false)
			T.expectEqual(p.chain, 1)
			for i = 2, TutorialRules.BHOP_CHAIN - 1 do
				T.expectEqual(hop(p, 1, 48, 30), false)
				T.expectEqual(p.chain, i)
			end
			T.expectEqual(hop(p, 1, 48, 30), true)
			T.expectEqual(p.done, true)
		end)

		T.it("remet la série à zéro si le joueur reste au sol plus que la fenêtre (Espace relâché)", function()
			local p = TutorialRules.newProgress("bhop")
			hop(p, 30, 48, 30)
			hop(p, 1, 48, 30)
			T.expectEqual(p.chain, 2)
			-- 0,25 s au sol avant de ressauter : nouvelle série
			T.expectEqual(hop(p, 16, 48, 30), false)
			T.expectEqual(p.chain, 1)
		end)

		T.it("garde la série pour un rebond juste dans la fenêtre", function()
			local p = TutorialRules.newProgress("bhop")
			hop(p, 30, 48, 30)
			hop(p, 6, 48, 30) -- 6 ticks = 0,094 s
			T.expectEqual(p.chain, 2)
		end)

		T.it("ne compte pas un saut sur place (vitesse sous BHOP_MIN_SPEED)", function()
			local p = TutorialRules.newProgress("bhop")
			for _ = 1, 8 do
				T.expectEqual(hop(p, 1, 48, 0.5), false)
			end
			T.expectEqual(p.chain, 0)
		end)
	end)

	T.describe("TutorialRules strafe", function()
		local air = { onGround = false, surfing = false, inGoal = false }

		T.it("réussit au seuil tenu STRAFE_HOLD en l'air", function()
			local p = TutorialRules.newProgress("strafe")
			local s = table.clone(air)
			s.speed = TutorialRules.STRAFE_SPEED
			local ticks = math.ceil(TutorialRules.STRAFE_HOLD / TICK)
			T.expectEqual(run(p, ticks - 1, s), false)
			T.expectEqual(run(p, 1, s), true)
		end)

		T.it("ne réussit pas sous le seuil, ni au sol, ni sur un pic d'un tick", function()
			local p = TutorialRules.newProgress("strafe")
			local slow = table.clone(air)
			slow.speed = TutorialRules.STRAFE_SPEED - 0.5
			T.expectEqual(run(p, 200, slow), false)
			T.expectEqual(run(p, 200, { onGround = true, surfing = false, speed = 80, inGoal = false }), false)
			local fast = table.clone(air)
			fast.speed = TutorialRules.STRAFE_SPEED + 30
			for _ = 1, 20 do
				T.expectEqual(run(p, 1, fast), false)
				run(p, 1, slow)
			end
			T.expectEqual(p.maxSpeed, TutorialRules.STRAFE_SPEED + 30)
		end)
	end)

	T.describe("TutorialRules surf", function()
		T.it("réussit posé sur le but après une face de surf", function()
			local p = TutorialRules.newProgress("surf")
			run(p, 100, { onGround = false, surfing = true, speed = 90, inGoal = false })
			T.expectEqual(run(p, 10, { onGround = false, surfing = false, speed = 90, inGoal = true }), false)
			T.expectEqual(run(p, 1, { onGround = true, surfing = false, speed = 90, inGoal = true }), true)
		end)

		T.it("refuse le but atteint après avoir seulement touché la face (moins de SURF_MIN_TIME)", function()
			local p = TutorialRules.newProgress("surf")
			-- Un contact d'un tick (saut puis air strafe qui frôle la face), puis 1 s en l'air
			run(p, 1, { onGround = false, surfing = true, speed = 60, inGoal = false })
			run(p, 64, { onGround = false, surfing = false, speed = 60, inGoal = false }) -- 1 tick + 0,25 s de grâce < SURF_MIN_TIME
			T.expectEqual(run(p, 5, { onGround = true, surfing = false, speed = 60, inGoal = true }), false)
		end)

		T.it("compte une glissade où le contact n'est vu que par instants (un tick sur huit)", function()
			local p = TutorialRules.newProgress("surf")
			for _ = 1, 16 do
				run(p, 1, { onGround = false, surfing = true, speed = 90, inGoal = false })
				run(p, 7, { onGround = false, surfing = false, speed = 90, inGoal = false })
			end
			T.expectEqual(p.surfTime >= TutorialRules.SURF_MIN_TIME, true)
			T.expectEqual(run(p, 1, { onGround = true, surfing = false, speed = 90, inGoal = true }), true)
		end)

		T.it("refuse le but atteint sans être passé par une face de surf", function()
			local p = TutorialRules.newProgress("surf")
			T.expectEqual(run(p, 10, { onGround = true, surfing = false, speed = 30, inGoal = true }), false)
		end)
	end)

	T.describe("TutorialRules.needsTutorial", function()
		T.it("seulement pour un compte neuf : ni tutoriel fait, ni statistiques", function()
			T.expectEqual(TutorialRules.needsTutorial("none", true), true)
		end)

		T.it("jamais pour un joueur existant, un tutoriel fait, ou une lecture en échec", function()
			T.expectEqual(TutorialRules.needsTutorial("none", false), false)
			T.expectEqual(TutorialRules.needsTutorial("done", true), false)
			T.expectEqual(TutorialRules.needsTutorial("unknown", true), false)
			T.expectEqual(TutorialRules.needsTutorial("none", nil), false)
		end)
	end)

	T.describe("TutorialRules.nextStage", function()
		T.it("enchaîne bhop, strafe, surf, puis la fin", function()
			T.expectEqual(TutorialRules.nextStage("bhop"), "strafe")
			T.expectEqual(TutorialRules.nextStage("strafe"), "surf")
			T.expectEqual(TutorialRules.nextStage("surf"), nil)
		end)
	end)

	T.describe("TutorialRules entrée (revue #711)", function()
		local free = { ready = true, loading = false, inTutorial = false, hasCharacter = false, spawning = false }
		local function with(over)
			local s = table.clone(free)
			for k, v in over do
				s[k] = v
			end
			return s
		end

		T.it("laisse entrer un joueur libre", function()
			T.expectEqual(TutorialRules.startRefusal(free), nil)
		end)

		T.it(
			"refuse pendant un chargement de la manche (JOUER restait bloqué), avec un personnage, ou déjà dedans",
			function()
				T.expectEqual(TutorialRules.startRefusal(with({ spawning = true })), "spawning")
				T.expectEqual(TutorialRules.startRefusal(with({ hasCharacter = true })), "has-character")
				T.expectEqual(TutorialRules.startRefusal(with({ loading = true })), "in-tutorial")
				T.expectEqual(TutorialRules.startRefusal(with({ inTutorial = true })), "in-tutorial")
				T.expectEqual(TutorialRules.startRefusal(with({ ready = false })), "not-ready")
			end
		)

		T.it("accepte la réponse DECLINE du client (garde du remote)", function()
			T.expectEqual(table.find(TutorialRules.CLIENT_MESSAGES, TutorialRules.DECLINE) ~= nil, true)
		end)
	end)
end
