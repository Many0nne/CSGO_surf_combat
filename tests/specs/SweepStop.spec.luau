return function(T, Loader)
	local SweepStop = Loader.new():require("src/shared/movement/SweepStop")

	-- Face de surf de Ski2 et contact relevés sur la sonde Probe.joints (#667) : surfeur presque parallèle à la face.
	local FACE = Vector3.new(0.781, 0.625, 0).Unit
	local SKIN = 0.015

	-- Cette méthode permet de donner l'écart à la face (le long de sa normale) après un arrêt devant elle, lorsque le
	-- contact est à hitDistance le long de moveDir.
	local function clearance(hitDistance, moveDir, normal)
		local moved = SweepStop.distance(hitDistance, moveDir, normal, SKIN)
		return (hitDistance - moved) * -moveDir:Dot(normal)
	end

	T.describe("SweepStop", function()
		T.it("contact de face : s'arrête à la marge du mur, comme avant", function()
			local wall = Vector3.new(0, 0, 1)
			T.expectNear(SweepStop.distance(0.4, -wall, wall, SKIN), 0.4 - SKIN, 1e-6)
		end)

		T.it("contact oblique : la marge est prise le long de la normale (DIST_EPSILON de Source)", function()
			local dir = Vector3.new(1, -1, 0).Unit
			local floor = Vector3.new(0, 1, 0)
			T.expectNear(clearance(0.4, dir, floor), SKIN, 1e-6)
		end)

		T.it("surfeur presque parallèle à la face : il reste à la marge, plus haut qu'une couture (#667)", function()
			-- contact à 0,4 stud dans un sous-pas (balayage de 0,5 stud au plus), le surfeur descend vers la face
			local dir = Vector3.new(0.06, -0.2, 1).Unit
			local gap = clearance(0.4, dir, FACE)
			T.expectNear(gap, SKIN, 1e-6)
			-- témoin, mesuré : mouvement (0,06 ; -0,08 ; 1,00) sur une face de normale (0,78 ; 0,63 ; 0) ; la marge prise
			-- le long du mouvement laisse moins que la couture de 0,0005 stud
			local shallow = Vector3.new(0.06, -0.08, 1).Unit
			local old = SKIN * -shallow:Dot(FACE)
			T.expect(old < 0.0005, "avant : écart " .. old)
		end)

		T.it("déjà plus près que la marge : on n'avance pas (fraction 0 de Source)", function()
			local dir = Vector3.new(0.06, -0.08, 1).Unit
			T.expectEqual(SweepStop.distance(0.0163, dir, FACE, SKIN), 0)
			-- contact rasant dans un sous-pas (balayage de 0,5 stud au plus) : on reste où l'on est, la clip rend la
			-- vitesse parallèle à la face et le rebond suivant ne la touche plus
			T.expectEqual(SweepStop.distance(0.3, dir, FACE, SKIN), 0)
		end)

		T.it("mouvement qui longe ou quitte le plan : arrêt à la marge le long du mouvement", function()
			local along = Vector3.new(0, 0, 1)
			T.expectNear(SweepStop.distance(0.3, along, FACE, SKIN), 0.3 - SKIN, 1e-6)
			T.expectEqual(SweepStop.distance(0.01, along, FACE, SKIN), 0)
		end)
	end)
end
