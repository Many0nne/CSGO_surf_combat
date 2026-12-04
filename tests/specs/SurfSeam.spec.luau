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

		-- Face de Ski2 sous la couture où le Blockcast a rendu la normale marchable (0 ; 0,73 ; -0,68) (#667)
		local SKI2 = Vector3.new(0.781, 0.625, 0).Unit

		T.it(
			"edgeInSurf : couture (même plan devant) et pli concave de quelques degrés : arête à passer",
			function()
				T.expect(SurfSeam.edgeInSurf(SKI2, SKI2), "couture entre pièces à fleur")
				T.expect(SurfSeam.edgeInSurf(SKI2, yaw(SKI2, 11.7)), "pli de 11,7°")
			end
		)

		T.it("edgeInSurf : vrai sol, crête et bord de rampe gardent le traitement Source", function()
			T.expect(not SurfSeam.edgeInSurf(FLOOR, FLOOR), "sol sous le contact")
			local lip = Vector3.new(-0.05, 0.92, 0.39).Unit
			T.expect(not SurfSeam.edgeInSurf(lip, SKI2), "lèvre marchable")
			-- crête de la première rampe : flancs (∓0,78 ; 0,58 ; 0,24), la face devant est l'autre flanc
			local left, right = Vector3.new(-0.78, 0.58, 0.24).Unit, Vector3.new(0.78, 0.58, 0.24).Unit
			T.expect(not SurfSeam.edgeInSurf(left, right), "crête")
			T.expect(not SurfSeam.edgeInSurf(SKI2, nil), "bord de rampe : rien devant")
			T.expect(not SurfSeam.edgeInSurf(nil, SKI2), "rien sous le contact")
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
			"faceUnder : à l'atterrissage, une rampe sous une normale d'arête (axe nul, mesurée sur le Huit)",
			function()
				local landingEdge = Vector3.new(0, 0.52, 0.85).Unit
				local face = Vector3.new(-0.64, 0.54, 0.54).Unit
				T.expect(SurfSeam.faceUnder(face, landingEdge), "arête au-dessus d'une rampe")
			end
		)

		T.it("faceUnder : refuse la face elle-même, un mur, un sol et l'absence de face", function()
			T.expect(not SurfSeam.faceUnder(FACE, FACE), "contact franc sur la rampe : normale déjà juste")
			T.expect(not SurfSeam.faceUnder(WALL, EDGE), "mur sous le contact")
			T.expect(not SurfSeam.faceUnder(FLOOR, EDGE), "sol : correction d'arête marchable existante")
			T.expect(not SurfSeam.faceUnder(nil, EDGE), "rayon sans contact")
		end)

		T.it("alongFace : direction du mouvement ramenée dans le plan de la face, nil si perpendiculaire", function()
			local d = SurfSeam.alongFace(Vector3.new(1, -0.3, 0.2).Unit, FACE)
			T.expect(d ~= nil, "direction rendue")
			T.expectNear((d :: Vector3):Dot(FACE), 0, 1e-4)
			T.expectNear((d :: Vector3).Magnitude, 1, 1e-4)
			T.expect(SurfSeam.alongFace(-FACE, FACE) == nil, "mouvement droit dans la face")
		end)

		T.it("liftOutcome : balayage relevé libre, ou vraie face plus loin (facette suivante pliée)", function()
			T.expectEqual(SurfSeam.liftOutcome(0, nil, false), "clear")
			T.expectEqual(SurfSeam.liftOutcome(0.01, 2.5, false), "face")
		end)

		T.it("liftOutcome : encore une fausse normale d'arête plus loin (mesuré sur le Huit : 0 → 0,17)", function()
			T.expectEqual(SurfSeam.liftOutcome(0, 0.17, true), "edge")
		end)

		T.it(
			"liftOutcome : vrai obstacle touché à la même distance ou plus près, même avec une normale suspecte",
			function()
				T.expectEqual(SurfSeam.liftOutcome(0.4, 0.42, false), "blocked")
				T.expectEqual(SurfSeam.liftOutcome(0.4, 0.42, true), "blocked")
				T.expectEqual(SurfSeam.liftOutcome(0.4, 0.2, true), "blocked")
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
