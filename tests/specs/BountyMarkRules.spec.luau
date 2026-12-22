-- BountyMarkRules (#825) : variantes de la marque, crâne lisible de loin, écrans où elle se montre, téléport reconnu.
return function(T, Loader)
	local loader = Loader.new()
	local Rules = loader:require("src/client/systems/game/BountyMarkRules")
	local Config = loader:require("src/shared/MovementConfig")

	T.describe("BountyMarkRules", function()
		T.it("variante demandée, sinon celle par défaut", function()
			T.expectEqual(Rules.variant("C"), Rules.VARIANTS.C)
			T.expectEqual(Rules.variant(nil), Rules.VARIANTS[Rules.DEFAULT])
			T.expectEqual(Rules.variant("Z"), Rules.VARIANTS[Rules.DEFAULT])
			T.expectEqual(Rules.variant(3), Rules.VARIANTS[Rules.DEFAULT])
		end)

		T.it("crâne : hauteur au FOV du jeu, jamais sous son plancher de loin", function()
			local variant = Rules.VARIANTS.B
			-- FOV vertical 90° : 2 × distance studs visibles en hauteur
			T.expectNear(
				Rules.skullHeight(variant, 50, 1080, 90),
				variant.skullStuds * 1080 / 100 + variant.skullPixels,
				0.01
			)
			T.expect(Rules.skullHeight(variant, 5000, 1080, 90) >= variant.skullPixels)
			-- Même part de l'écran en 720p et en 1440p
			for _, height in { 720, 1440 } do
				local share = Rules.skullHeight(variant, 200, height, 90) / height
				T.expectNear(share, Rules.skullHeight(variant, 200, 1080, 90) / 1080, 0.001)
			end
		end)

		T.it("traînée : largeur d'origine de près, plancher en px de loin, bornée", function()
			local variant = Rules.VARIANTS.B
			T.expectEqual(Rules.trailScale(variant, 40), 1)
			local width = variant.trailWidth * Rules.trailScale(variant, 400)
			T.expectNear(width * 1080 / 800, variant.trailPixels, 0.01)
			T.expectEqual(Rules.trailScale(variant, 1e6), Rules.TRAIL_SCALE_MAX)
		end)

		T.it("traînée : n'atteint jamais la caméra d'un poursuivant, durée entière de loin", function()
			for _, variant in Rules.VARIANTS do
				for _, speed in { 30, 120, 300 } do
					local length = Rules.trailLifetime(variant, 60, speed) * speed
					T.expect(length <= 60 * Rules.TRAIL_REACH + 0.01, "longueur " .. length)
				end
				T.expectEqual(Rules.trailLifetime(variant, 400, 120), variant.trailLifetime)
				T.expectEqual(Rules.trailLifetime(variant, 5, 0), variant.trailLifetime, "immobile")
			end
		end)

		T.it("montrée en partie seulement", function()
			T.expect(Rules.shownIn("IN_ROUND"))
			T.expect(Rules.shownIn("DEAD"))
			for _, state in { "MENU", "SPAWNING", "RESULT", "INFOS" } do
				T.expect(not Rules.shownIn(state), state)
			end
			T.expect(not Rules.shownIn(nil))
		end)

		T.it("téléport : jamais à la vitesse maximale du jeu, reconnu pour un envoi en prison", function()
			T.expect(not Rules.isTeleport(Config.MAX_SPEED_SERVER * 0.1, 0.1))
			T.expect(not Rules.isTeleport(Config.MAX_SPEED_SERVER * 0.5, 0.5), "client qui saccade")
			T.expect(Rules.isTeleport(500, 0.1))
		end)
	end)
end
