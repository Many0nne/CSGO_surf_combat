-- BountyMarkRules (#825) : variantes de la marque, couronne lisible de loin, écrans où elle se montre, téléport reconnu.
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

		T.it("couleur de traînée demandée, sinon celle par défaut", function()
			T.expectEqual(Rules.trailColor("rouge"), Rules.TRAIL_COLORS.rouge)
			T.expectEqual(Rules.trailColor(nil), Rules.TRAIL_COLORS[Rules.TRAIL_DEFAULT])
			T.expectEqual(Rules.trailColor("vert"), Rules.TRAIL_COLORS[Rules.TRAIL_DEFAULT])
		end)

		T.it("couronne : à l'échelle du joueur de près, plancher en px de loin", function()
			for name, variant in Rules.VARIANTS do
				T.expectEqual(Rules.crownWidth(variant, 5), variant.studs, name)
				-- Un personnage fait un peu plus de 5 studs : jamais plus large que lui jusqu'à 40 studs
				T.expect(Rules.crownWidth(variant, 40) < 5, name)
				-- 400 studs au FOV vertical 90° : 800 studs visibles sur la hauteur de l'écran
				T.expectNear(Rules.crownWidth(variant, 400) * 1080 / 800, variant.pixels, 0.01)
			end
		end)

		T.it(
			"tête suivie sans à-coup : un saut d'animation de 2 studs bouge peu la couronne, qui finit au bon endroit",
			function()
				local low, high = Vector3.new(0, 3, 0), Vector3.new(1, 5, 0)
				local down = Rules.followHead(high, low, 1 / 60)
				T.expect(high.Y - down.Y < 0.04, "descente " .. high.Y - down.Y)
				local up = Rules.followHead(low, high, 1 / 60)
				T.expect(up.Y - low.Y < 0.2 and up.Y > low.Y, "montée " .. up.Y - low.Y)
				local offset = low
				for _ = 1, 240 do
					offset = Rules.followHead(offset, high, 1 / 60)
				end
				T.expectNear(offset.Y, high.Y, 0.01)
				T.expectNear(offset.X, high.X, 0.01)
			end
		)

		T.it("traînée : largeur d'origine de près, plancher en px de loin, bornée", function()
			T.expectEqual(Rules.trailScale(40), 1)
			local width = Rules.TRAIL_WIDTH * Rules.trailScale(400)
			T.expectNear(width * 1080 / 800, Rules.TRAIL_PIXELS, 0.01)
			T.expectEqual(Rules.trailScale(1e6), Rules.TRAIL_SCALE_MAX)
		end)

		T.it("traînée : n'atteint jamais la caméra d'un poursuivant, durée entière de loin", function()
			for _, speed in { 30, 120, 300 } do
				local length = Rules.trailLifetime(60, speed) * speed
				T.expect(length <= 60 * Rules.TRAIL_REACH + 0.01, "longueur " .. length)
			end
			T.expectEqual(Rules.trailLifetime(400, 120), Rules.TRAIL_LIFETIME)
			T.expectEqual(Rules.trailLifetime(5, 0), Rules.TRAIL_LIFETIME, "immobile")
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
