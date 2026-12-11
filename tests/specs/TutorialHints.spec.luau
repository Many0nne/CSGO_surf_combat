return function(T, Loader)
	local Hints = Loader.new():require("src/shared/TutorialHints")

	-- Cette méthode permet de fabriquer un geste par défaut (bon geste d'air strafe vers la droite) lorsqu'un test n'en
	-- change que quelques champs.
	local function gesture(over: { [string]: any }): any
		local g = {
			stage = "strafe",
			onGround = false,
			groundTime = 0,
			surfing = false,
			speed = 35,
			forward = false,
			left = false,
			right = true,
			jumpHeld = true,
			yawRate = 120,
			aim = 0,
			backward = false,
		}
		for key, value in over do
			g[key] = value
		end
		return g
	end

	T.describe("TutorialHints.classify", function()
		T.it("ne dit rien d'un bon air strafe (touche et souris du même côté)", function()
			T.expectEqual(Hints.classify(gesture({})), nil)
			T.expectEqual(Hints.classify(gesture({ right = false, left = true, yawRate = -150 })), nil)
		end)

		T.it("signale la souris du côté opposé à la touche", function()
			T.expectEqual(Hints.classify(gesture({ yawRate = -120 })), "SAME_SIDE")
			T.expectEqual(Hints.classify(gesture({ right = false, left = true, yawRate = 90 })), "SAME_SIDE")
		end)

		T.it("ne signale pas la souris opposée en marche arrière (vitesse vers l'arrière de la caméra)", function()
			T.expectEqual(Hints.classify(gesture({ yawRate = -120, backward = true })), nil)
			T.expectEqual(Hints.classify(gesture({ right = false, left = true, yawRate = 90, backward = true })), nil)
		end)

		T.it("signale Z tenu en l'air avant tout le reste", function()
			T.expectEqual(Hints.classify(gesture({ forward = true, yawRate = -120 })), "RELEASE_FORWARD")
		end)

		T.it("signale la souris sans touche, puis la touche sans souris", function()
			T.expectEqual(Hints.classify(gesture({ right = false })), "PRESS_SIDE")
			T.expectEqual(Hints.classify(gesture({ yawRate = 0 })), "TURN_MOUSE")
		end)

		T.it("signale un séjour au sol trop long (Espace relâché), pas un rebond", function()
			T.expectEqual(Hints.classify(gesture({ onGround = true, groundTime = 0.02 })), nil)
			T.expectEqual(Hints.classify(gesture({ onGround = true, groundTime = 0.5 })), "HOLD_SPACE")
		end)

		T.it("au bhop : avancer à l'arrêt, sinon garder Espace", function()
			local stopped = gesture({ stage = "bhop", onGround = true, groundTime = 1, speed = 0, right = false })
			T.expectEqual(Hints.classify(stopped), "FORWARD")
			local running = gesture({ stage = "bhop", onGround = true, groundTime = 1, forward = true, speed = 30 })
			T.expectEqual(Hints.classify(running), "HOLD_SPACE")
			T.expectEqual(Hints.classify(gesture({ stage = "bhop", forward = true, right = false })), nil)
		end)

		T.it("au surf : Z lâché d'abord, puis regard le long de la rampe", function()
			local ramp = { stage = "surf", surfing = true, yawRate = 0 }
			local function on(over)
				local g = table.clone(ramp)
				for key, value in over do
					g[key] = value
				end
				return gesture(g)
			end
			T.expectEqual(Hints.classify(on({ forward = true })), "RELEASE_FORWARD_RAMP")
			T.expectEqual(Hints.classify(on({ forward = true, right = false })), "RELEASE_FORWARD_RAMP")
			T.expectEqual(Hints.classify(on({ aim = 20 })), "ALONG_RAMP")
			T.expectEqual(Hints.classify(on({ aim = -20 })), "ALONG_RAMP")
			T.expectEqual(Hints.classify(on({ aim = 8 })), nil)
			T.expectEqual(Hints.fixes("ALONG_RAMP", on({ aim = 7 })), false)
			T.expectEqual(Hints.fixes("ALONG_RAMP", on({ aim = 4 })), true)
			T.expectEqual(Hints.fixes("RELEASE_FORWARD_RAMP", on({ forward = true })), false)
			T.expectEqual(Hints.fixes("RELEASE_FORWARD_RAMP", on({})), true)
		end)

		T.it("au surf : D tenu sur la rampe, rien avant", function()
			T.expectEqual(Hints.classify(gesture({ stage = "surf", surfing = true, right = false })), "HOLD_RIGHT")
			T.expectEqual(Hints.classify(gesture({ stage = "surf", surfing = true, left = true })), "HOLD_RIGHT")
			T.expectEqual(Hints.classify(gesture({ stage = "surf", surfing = true, yawRate = 0 })), nil)
			T.expectEqual(Hints.classify(gesture({ stage = "surf", surfing = false, right = false })), nil)
		end)
	end)

	T.describe("TutorialHints.fixes (variante figée)", function()
		T.it("reprend quand la touche et la souris vont du même côté", function()
			T.expectEqual(Hints.fixes("SAME_SIDE", gesture({ yawRate = -120 })), false)
			T.expectEqual(Hints.fixes("SAME_SIDE", gesture({})), true)
			T.expectEqual(Hints.fixes("PRESS_SIDE", gesture({ right = false })), false)
			T.expectEqual(Hints.fixes("PRESS_SIDE", gesture({ right = false, left = true, yawRate = -60 })), true)
		end)

		T.it("reprend Z lâché avec une touche de côté, D tenu sur la rampe", function()
			T.expectEqual(Hints.fixes("RELEASE_FORWARD", gesture({ forward = true })), false)
			T.expectEqual(Hints.fixes("RELEASE_FORWARD", gesture({ yawRate = 0 })), true)
			T.expectEqual(Hints.fixes("HOLD_RIGHT", gesture({ right = false })), false)
			T.expectEqual(Hints.fixes("HOLD_RIGHT", gesture({ yawRate = 0 })), true)
		end)
	end)

	T.describe("TutorialHints.update", function()
		local TICK = 1 / 64

		T.it("montre une erreur seulement si elle dure SHOW_DELAY", function()
			local t = Hints.newTracker()
			for _ = 1, math.floor(Hints.SHOW_DELAY / TICK) - 1 do
				T.expectEqual(Hints.update(t, "SAME_SIDE", TICK), nil)
			end
			-- Corrigée juste avant : rien
			T.expectEqual(Hints.update(t, nil, TICK), nil)
			for _ = 1, math.ceil(Hints.SHOW_DELAY / TICK) + 1 do
				Hints.update(t, "SAME_SIDE", TICK)
			end
			T.expectEqual(t.shown, "SAME_SIDE")
		end)

		T.it("garde l'indice CLEAR_DELAY après sa correction, puis le retire", function()
			local t = Hints.newTracker()
			for _ = 1, 40 do
				Hints.update(t, "TURN_MOUSE", TICK)
			end
			for _ = 1, math.floor(Hints.CLEAR_DELAY / TICK) - 1 do
				T.expectEqual(Hints.update(t, nil, TICK), "TURN_MOUSE")
			end
			for _ = 1, 3 do
				Hints.update(t, nil, TICK)
			end
			T.expectEqual(t.shown, nil)
		end)
	end)
end
