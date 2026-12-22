-- BountyBannerRules (#825) : annonces de mise à prix une à la fois, dans l'ordre, en attente en lunette, oubliées trop
-- vieilles.
return function(T, Loader)
	local Rules = Loader.new():require("src/client/ui/BountyBannerRules")

	-- Cette méthode permet de lire le message montré après un pas de la file lorsqu'un test l'avance.
	local function step(state, now: number, dt: number, visible: boolean)
		local item = Rules.step(state, now, dt, visible)
		return item and item.message
	end

	T.describe("BountyBannerRules", function()
		T.it("chute puis nouveau marqué arrivés ensemble : l'une après l'autre, chacune son temps", function()
			local state = Rules.new()
			Rules.push(state, "brisée", 0)
			Rules.push(state, "à prix", 0)
			T.expectEqual(step(state, 0, 0, true), "brisée")
			T.expectEqual(step(state, 1, 1, true), "brisée")
			T.expectEqual(step(state, Rules.HOLD, Rules.HOLD - 1, true), "à prix")
			T.expectEqual(step(state, 2 * Rules.HOLD - 0.1, Rules.HOLD - 0.1, true), "à prix")
			T.expect(not Rules.isEmpty(state))
			T.expectEqual(step(state, 2 * Rules.HOLD, 0.1, true), nil)
			T.expect(Rules.isEmpty(state))
		end)

		T.it("lunette : l'annonce attend et garde son temps à l'écran", function()
			local state = Rules.new()
			Rules.push(state, "à prix", 0)
			T.expectEqual(step(state, 1, 1, false), nil)
			T.expect(not Rules.isEmpty(state))
			T.expectEqual(step(state, 2, 1, true), "à prix")
			T.expectEqual(step(state, 4, 2, false), nil, "relunette")
			T.expectEqual(step(state, 5, 1, true), "à prix", "encore à lire")
		end)

		T.it("trop vieille : oubliée, en attente comme en cours", function()
			local state = Rules.new()
			Rules.push(state, "à prix", 0)
			T.expectEqual(step(state, Rules.MAX_AGE + 1, 1, true), nil)
			T.expect(Rules.isEmpty(state))
			Rules.push(state, "brisée", 20)
			T.expectEqual(step(state, 20, 0, true), "brisée")
			step(state, 20 + Rules.MAX_AGE + 1, 9, false)
			T.expect(Rules.isEmpty(state))
		end)

		T.it("rafale : les plus récentes restent", function()
			local state = Rules.new()
			for i = 1, Rules.MAX_PENDING + 2 do
				Rules.push(state, i, 0)
			end
			T.expectEqual(#state.pending, Rules.MAX_PENDING)
			T.expectEqual(step(state, 0, 0, true), 3)
		end)
	end)
end
