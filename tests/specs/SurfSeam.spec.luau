return function(T, Loader)
	local SurfSeam = Loader.new():require("src/shared/movement/SurfSeam")

	-- Valeurs relevées sur le Huit (#637, trace MOVE_DEBUG) : normale de la face de la rampe, et normale rendue par le
	-- Blockcast quand il accroche l'arête de la pièce suivante.
	local FACE = Vector3.new(0.03, 0.54, -0.84).Unit
	local EDGE = Vector3.new(0.94, 0.33, 0).Unit
	local WALL = Vector3.new(0, 0, 1)
	local FLOOR = Vector3.new(0, 1, 0)

	-- Cette méthode permet de tourner une normale de `deg` degrés autour de l'axe vertical (pli entre facettes).
	local function yaw(n, deg)
		return CFrame.Angles(0, math.rad(deg), 0):VectorToWorldSpace(n)
	end

	T.describe("SurfSeam", function()
		T.it("isSurf : rampe de surf oui, sol marchable et mur non", function()
			T.expect(SurfSeam.isSurf(FACE), "face du Huit")
			T.expect(not SurfSeam.isSurf(FLOOR), "sol")
			T.expect(not SurfSeam.isSurf(WALL), "mur")
		end)

		T.it("suspect : la normale d'arête du Blockcast est revérifiée en surf, la face elle-même non", function()
			T.expect(SurfSeam.suspect(EDGE, FACE), "normale d'arête")
			T.expect(not SurfSeam.suspect(FACE, FACE), "face de la rampe")
			T.expect(not SurfSeam.suspect(EDGE, nil), "hors surf : rien à revérifier")
			T.expect(not SurfSeam.suspect(EDGE, FLOOR), "référence marchable : correction d'arête existante")
		end)

		T.it("faceMatches : une face qui prolonge la rampe (même plan ou pli de quelques degrés)", function()
			T.expect(SurfSeam.faceMatches(FACE, FACE), "même plan")
			T.expect(SurfSeam.faceMatches(yaw(FACE, 8), FACE), "pli de 8°")
		end)

		T.it("faceMatches : refuse un mur, un sol, une autre rampe et l'absence de face", function()
			T.expect(not SurfSeam.faceMatches(WALL, FACE), "mur")
			T.expect(not SurfSeam.faceMatches(FLOOR, FACE), "sol")
			T.expect(not SurfSeam.faceMatches(yaw(FACE, 40), FACE), "rampe tournée de 40°")
			T.expect(not SurfSeam.faceMatches(Vector3.new(-0.03, 0.54, 0.84).Unit, FACE), "face d'en face (V)")
			T.expect(not SurfSeam.faceMatches(nil, FACE), "rayon sans contact")
			T.expect(not SurfSeam.faceMatches(FACE, nil), "pas de rampe en cours")
		end)

		T.it(
			"cleared : l'arête est passée si le balayage relevé ne touche rien ou touche nettement plus loin",
			function()
				T.expect(SurfSeam.cleared(0, nil), "voie libre")
				T.expect(SurfSeam.cleared(0.01, 2.5), "touche plus loin (facette suivante pliée)")
				T.expect(not SurfSeam.cleared(0.4, 0.42), "vrai mur : même distance")
				T.expect(not SurfSeam.cleared(0.4, 0.2), "plus près")
			end
		)

		T.it("slideOnFace : vitesse gardée dans le plan (aucune perte), comme sur une dalle unique", function()
			local along = Vector3.new(1, 0, 0):Cross(FACE).Unit * 250
			local v = SurfSeam.slideOnFace(along, FACE)
			T.expectNear(v.Magnitude, 250, 1e-3)
		end)

		T.it("slideOnFace : un pli concave retire seulement 1 - cos du pli (ClipVelocity Source)", function()
			local face = FACE
			local tangent = Vector3.new(0, 1, 0):Cross(face).Unit -- horizontal, dans le plan de la face
			local folded = (face * math.cos(math.rad(5)) - tangent * math.sin(math.rad(5))).Unit
			local v = SurfSeam.slideOnFace(tangent * 250, folded)
			T.expectNear(v:Dot(folded), 0, 1e-3)
			T.expectNear(v.Magnitude, 250 * math.cos(math.rad(5)), 1e-3)
		end)

		T.it("slideOnFace : vitesse qui s'éloigne de la face (pli convexe) gardée telle quelle", function()
			local v = Vector3.new(100, 30, 0) + FACE * 5
			T.expectEqual(SurfSeam.slideOnFace(v, FACE), v)
		end)

		T.it(
			"la clip contre la normale d'arête faisait perdre l'essentiel de la vitesse (régression #637)",
			function()
				-- vitesse le long de la face, clippée contre la normale d'arête comme avant le correctif
				local along = (Vector3.new(1, 0, 0) - FACE * FACE.X).Unit * 251
				local backoff = along:Dot(EDGE)
				local before = (along - EDGE * backoff).Magnitude
				T.expect(before < 0.5 * 251, "témoin : la fausse normale coûte plus de la moitié, " .. before)
				T.expectNear(SurfSeam.slideOnFace(along, FACE).Magnitude, 251, 1e-3)
			end
		)
	end)
end
