return function(T, Loader)
	local MapRules = Loader.new():require("src/shared/MapRules")

	T.describe("MapRules.contains", function()
		local cf = CFrame.new(10, 5, 0) * CFrame.Angles(0, math.rad(90), 0)
		local size = Vector3.new(4, 10, 20)

		T.it("suit l'orientation de la boîte", function()
			-- tournée de 90° : sa longueur (Z local, 20) est sur l'axe X du monde
			T.expectEqual(MapRules.contains(cf, size, Vector3.new(19, 5, 0), 0), true)
			T.expectEqual(MapRules.contains(cf, size, Vector3.new(10, 5, 5), 0), false)
		end)

		T.it("élargit la boîte de la marge", function()
			T.expectEqual(MapRules.contains(cf, size, Vector3.new(10, 5, 2.5), 0), false)
			T.expectEqual(MapRules.contains(cf, size, Vector3.new(10, 5, 2.5), 1), true)
		end)
	end)

	T.describe("MapRules.velocityAfter", function()
		local fwd = Vector3.new(0, 0, -1)

		T.it("impose la vitesse d'un geyser ou d'un lanceur", function()
			local set = Vector3.new(-40, 100, 50)
			T.expectEqual(MapRules.velocityAfter("Geyser", Vector3.new(5, 0, 0), set, nil, fwd, 300), set)
			T.expectEqual(MapRules.velocityAfter("Launcher", Vector3.zero, set, nil, fwd, 300), set)
		end)

		T.it(
			"borne un geyser ou un lanceur trop rapide à MAX_SPEED_SERVER, même direction, quel que soit maxSpeed (#212)",
			function()
				local set = Vector3.new(0, 600, 800)
				local limit = Loader.new():require("src/shared/MovementConfig").MAX_SPEED_SERVER
				local v = MapRules.velocityAfter("Launcher", Vector3.zero, set, nil, fwd, 420)
				T.expectNear(v.Magnitude, limit, 1e-4)
				T.expectNear(v.Y / v.Z, 600 / 800, 1e-4)
				T.expectEqual(MapRules.velocityAfter("Geyser", Vector3.zero, nil, nil, fwd, 450), nil)
			end
		)

		T.it("amène un joueur sous la cible à la cible, sens du mouvement, verticale intacte (#642)", function()
			-- entrée à 100 horizontal (60, 80), cible 300 : sortie à 300 dans la même direction
			local v = MapRules.velocityAfter("Portal", Vector3.new(60, -20, 80), nil, 300, fwd, 420)
			T.expectNear(Vector3.new(v.X, 0, v.Z).Magnitude, 300, 1e-4)
			T.expectNear(v.X / v.Z, 60 / 80, 1e-4)
			T.expectNear(v.Y, -20, 1e-4)
			-- entrée à 150 → 300
			local v150 = MapRules.velocityAfter("Portal", Vector3.new(0, 0, 150), nil, 300, fwd, 420)
			T.expectNear(v150.Z, 300, 1e-4)
		end)

		T.it("ne change rien à la cible ou au-dessus (entrée à 350 → 350)", function()
			local at = MapRules.velocityAfter("Portal", Vector3.new(0, 5, 300), nil, 300, fwd, 420)
			T.expectNear(at.Z, 300, 1e-4)
			T.expectNear(at.Y, 5, 1e-4)
			local over = MapRules.velocityAfter("Portal", Vector3.new(0, 0, 350), nil, 300, fwd, 420)
			T.expectNear(over.Z, 350, 1e-4)
		end)

		T.it("plafonne la cible à maxSpeed", function()
			local v = MapRules.velocityAfter("Portal", Vector3.new(0, 0, 100), nil, 500, fwd, 420)
			T.expectNear(v.Z, 420, 1e-4)
		end)

		T.it("pousse à la cible dans l'axe du portique quand le joueur est presque arrêté", function()
			local v = MapRules.velocityAfter("Portal", Vector3.new(0.2, 0, 0), nil, 300, fwd, 420)
			T.expectNear(v.Z, -300, 1e-3)
			T.expectNear(v.X, 0, 1e-4)
		end)

		T.it("ignore un boost mal configuré", function()
			T.expectEqual(MapRules.velocityAfter("Portal", Vector3.zero, nil, nil, fwd, 300), nil)
			T.expectEqual(MapRules.velocityAfter("Portal", Vector3.new(0, 0, 50), nil, 0 / 0, fwd, 420), nil)
			T.expectEqual(MapRules.velocityAfter("Portal", Vector3.new(0, 0, 50), nil, -5, fwd, 420), nil)
			T.expectEqual(MapRules.velocityAfter("Inconnu", Vector3.zero, Vector3.one, 10, fwd, 300), nil)
		end)
	end)

	T.describe("MapRules.isBelowKillHeight", function()
		T.it("tue sous la hauteur de la map, et jamais sans hauteur déclarée", function()
			T.expectEqual(MapRules.isBelowKillHeight(-61, -60), true)
			T.expectEqual(MapRules.isBelowKillHeight(-59, -60), false)
			T.expectEqual(MapRules.isBelowKillHeight(-1000, nil), false)
		end)
	end)

	T.describe("MapRules.isInKillVolume", function()
		T.it("tue dans l'un des volumes (la mer de Radoub), pas à côté ni sans volume (#593)", function()
			local volumes = {
				{ cf = CFrame.new(0, 20, -100), size = Vector3.new(400, 50, 100) },
				{ cf = CFrame.new(300, 20, 0), size = Vector3.new(100, 50, 300) },
			}
			T.expectEqual(MapRules.isInKillVolume(volumes, Vector3.new(10, 44, -60)), true)
			T.expectEqual(MapRules.isInKillVolume(volumes, Vector3.new(300, 0, 100)), true)
			-- sur le quai, au-dessus du haut du volume (y 45), et à côté
			T.expectEqual(MapRules.isInKillVolume(volumes, Vector3.new(10, 64, -60)), false)
			T.expectEqual(MapRules.isInKillVolume(volumes, Vector3.new(10, 20, 0)), false)
			T.expectEqual(MapRules.isInKillVolume({}, Vector3.new(0, 20, -100)), false)
		end)
	end)

	T.describe("MapRules.ballisticVelocity", function()
		T.it("atteint la cible au temps demandé", function()
			local from, to, t, g = Vector3.new(0, 0, 0), Vector3.new(-60, 36, 70), 1.3, -110
			local v = MapRules.ballisticVelocity(from, to, t, g)
			local reached = from + v * t + Vector3.new(0, 0.5 * g * t * t, 0)
			T.expectNear((reached - to).Magnitude, 0, 1e-3)
		end)
	end)
end
