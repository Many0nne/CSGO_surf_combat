-- Sous-gestes du tutoriel (#702) : une consigne à la fois, jamais réaffichée une fois réussie, indices limités aux
-- sous-gestes déjà montrés.
return function(T, Loader)
	local Steps = Loader.new():require("src/shared/TutorialSteps")
	local TICK = 1 / 64

	-- Cette méthode permet de jouer `count` pas identiques lorsqu'un test décrit un geste ; renvoie le dernier acquis.
	local function play(state, stage, count: number, sample): string?
		local got = nil
		for _ = 1, count do
			local s = table.clone(sample)
			s.dt = TICK
			got = Steps.observe(state, stage, s) or got
		end
		return got
	end

	T.describe("TutorialSteps progression", function()
		T.it("bhop : Z d'abord, puis Espace une fois que le joueur avance", function()
			local state = Steps.newState()
			T.expectEqual(Steps.current(state, "bhop"), "bhop.forward")
			T.expectEqual(play(state, "bhop", 10, { onGround = true, forward = false, speed = 0 }), nil)
			T.expectEqual(play(state, "bhop", 10, { onGround = true, forward = true, speed = 4 }), nil)
			T.expectEqual(play(state, "bhop", 1, { onGround = true, forward = true, speed = 12 }), "bhop.forward")
			T.expectEqual(Steps.current(state, "bhop"), "bhop.jump")
		end)

		T.it("air strafe : Z barrée jusqu'à un saut fait sans Z, puis Q/D + souris", function()
			local state = Steps.newState()
			Steps.completeStage(state, "bhop")
			T.expectEqual(Steps.current(state, "strafe"), "strafe.release")
			-- En l'air Z tenu, puis un saut trop court sans Z : rien
			T.expectEqual(play(state, "strafe", 40, { onGround = false, forward = true, speed = 30 }), nil)
			T.expectEqual(play(state, "strafe", 10, { onGround = false, forward = false, speed = 30 }), nil)
			T.expectEqual(play(state, "strafe", 1, { onGround = true, forward = false, speed = 30 }), nil)
			local enough = math.ceil(Steps.RELEASE_AIR / TICK)
			T.expectEqual(
				play(state, "strafe", enough, { onGround = false, forward = false, speed = 30 }),
				"strafe.release"
			)
			T.expectEqual(Steps.current(state, "strafe"), "strafe.turn")
		end)

		T.it("une chute qui relance l'étape ne remontre pas un sous-geste acquis", function()
			local state = Steps.newState()
			play(state, "bhop", 1, { onGround = true, forward = true, speed = 30 })
			-- Le client garde la même progression d'un départ d'étape à l'autre : rien ne la remet à zéro
			T.expectEqual(Steps.current(state, "bhop"), "bhop.jump")
			T.expectEqual(play(state, "bhop", 5, { onGround = true, forward = false, speed = 0 }), nil)
			T.expectEqual(Steps.current(state, "bhop"), "bhop.jump")
		end)

		T.it("surf : un seul sous-geste, D + arête", function()
			local state = Steps.newState()
			T.expectEqual(Steps.current(state, "surf"), "surf.ride")
			T.expectEqual(play(state, "surf", 100, { onGround = false, forward = false, speed = 100 }), nil)
		end)
	end)

	T.describe("TutorialSteps.allowsHint", function()
		T.it("tait un indice sur un sous-geste pas encore montré", function()
			local state = Steps.newState()
			T.expectEqual(Steps.allowsHint(state, "bhop", "HOLD_SPACE"), false)
			Steps.completeStage(state, "bhop")
			T.expectEqual(Steps.allowsHint(state, "strafe", "SAME_SIDE"), false)
			T.expectEqual(Steps.allowsHint(state, "strafe", "PRESS_SIDE"), false)
		end)

		T.it("tait un indice qui redit la consigne affichée", function()
			local state = Steps.newState()
			T.expectEqual(Steps.allowsHint(state, "bhop", "FORWARD"), false)
			Steps.completeStage(state, "bhop")
			T.expectEqual(Steps.allowsHint(state, "strafe", "RELEASE_FORWARD"), false)
			T.expectEqual(Steps.allowsHint(state, "surf", "HOLD_RIGHT"), false)
		end)

		T.it("remontre un sous-geste acquis en indice d'erreur (Z reprise en l'air, Espace lâché)", function()
			local state = Steps.newState()
			Steps.completeStage(state, "bhop")
			local enough = math.ceil(Steps.RELEASE_AIR / TICK)
			play(state, "strafe", enough, { onGround = false, forward = false, speed = 30 })
			T.expectEqual(Steps.allowsHint(state, "strafe", "RELEASE_FORWARD"), true)
			T.expectEqual(Steps.allowsHint(state, "strafe", "HOLD_SPACE"), true)
			T.expectEqual(Steps.allowsHint(state, "strafe", "SAME_SIDE"), true)
		end)

		T.it("au surf : Z barrée et regard dans l'axe en indice seulement", function()
			local state = Steps.newState()
			T.expectEqual(Steps.allowsHint(state, "surf", "RELEASE_FORWARD_RAMP"), true)
			T.expectEqual(Steps.allowsHint(state, "surf", "ALONG_RAMP"), true)
		end)
	end)
end
