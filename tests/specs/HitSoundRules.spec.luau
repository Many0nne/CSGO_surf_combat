-- Son de retour de touche (#726) : choix touche / tête / kill.
return function(T, Loader)
	local HitSoundRules = Loader.new():require("src/shared/HitSoundRules")
	local Kind = HitSoundRules.Kind

	T.describe("HitSoundRules.kindFor (#726)", function()
		T.it("touche simple", function()
			T.expectEqual(HitSoundRules.kindFor(false, false), Kind.HIT)
		end)

		T.it("tête sans kill", function()
			T.expectEqual(HitSoundRules.kindFor(false, true), Kind.HEAD)
		end)

		T.it("kill : remplace le tick, tête comprise", function()
			T.expectEqual(HitSoundRules.kindFor(true, false), Kind.KILL)
			T.expectEqual(HitSoundRules.kindFor(true, true), Kind.KILL)
		end)

		T.it("arguments absents : touche simple", function()
			T.expectEqual(HitSoundRules.kindFor(nil, nil), Kind.HIT)
		end)
	end)
end
