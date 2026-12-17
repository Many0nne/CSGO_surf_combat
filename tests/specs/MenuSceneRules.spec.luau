return function(T, Loader)
	local Rules = Loader.new():require("src/client/systems/game/MenuSceneRules")

	-- Cette méthode permet de comparer deux nombres à une tolérance près lorsqu'un calcul trigonométrique arrondit.
	local function near(a, b, eps)
		return math.abs(a - b) <= (eps or 1e-6)
	end

	-- Cette méthode permet d'écrire un vecteur sans Vector3 (absent sous Lune) lorsqu'on appelle une règle géométrique.
	local function vec(x, y, z)
		return { X = x, Y = y, Z = z }
	end

	T.describe("MenuSceneRules.damp", function()
		T.it("se rapproche de la cible sans la dépasser", function()
			T.expectEqual(Rules.damp(0, 10, 0.1, 5), 5)
			T.expectEqual(Rules.damp(0, 10, 1, 5), 10)
		end)
	end)

	T.describe("MenuSceneRules.aimAngles", function()
		T.it("regarde droit devant quand le curseur est centré", function()
			local a = Rules.aimAngles(0, 0)
			T.expectEqual(a.camYaw, -0)
			T.expectEqual(a.camPitch, -0)
		end)

		T.it("tourne légèrement vers le curseur", function()
			T.expectEqual(Rules.aimAngles(1, 0).camYaw < 0, true)
			T.expectEqual(Rules.aimAngles(0, 1).camPitch < 0, true)
			T.expectEqual(math.abs(Rules.aimAngles(1, 1).camYaw) <= 2, true)
		end)
	end)

	T.describe("MenuSceneRules.fitFov", function()
		T.it("garde le FOV au format de référence et sur un écran plus large", function()
			T.expectEqual(Rules.fitFov(35.12, 16 / 9, 16 / 9), 35.12)
			T.expectEqual(Rules.fitFov(35.12, 16 / 9, 21 / 9), 35.12)
		end)

		T.it("ouvre le FOV en 4:3 pour garder la largeur du 16:9", function()
			T.expectEqual(near(Rules.fitFov(35.12, 16 / 9, 4 / 3), 45.75, 0.02), true)
		end)
	end)

	T.describe("MenuSceneRules.closeUp", function()
		T.it("recule pour que l'objet couvre la fraction voulue de la largeur", function()
			-- 40° vertical en 16:9 : demi-largeur de 0,647 par stud de distance
			local distance, offset = Rules.closeUp(4.4, 40, 16 / 9, 0.5, 0.5)
			T.expectEqual(near(distance, 4.4 / 0.647, 0.01), true)
			T.expectEqual(near(offset, 0), true)
		end)

		T.it("décale la caméra à gauche pour poser l'objet à droite de l'écran", function()
			-- 0,68 : 36 % de la demi-largeur à droite du centre, soit 0,36 x 4,4 studs (l'objet couvre la moitié)
			local _, offset = Rules.closeUp(4.4, 40, 16 / 9, 0.5, 0.68)
			T.expectEqual(near(offset, 0.36 * 4.4, 0.01), true)
		end)

		T.it("rapproche la caméra d'un objet plus court", function()
			T.expectEqual(Rules.closeUp(2.7, 40, 16 / 9, 0.5, 0.68) < Rules.closeUp(4.4, 40, 16 / 9, 0.5, 0.68), true)
		end)
	end)

	T.describe("MenuSceneRules.inView", function()
		local eye, forward = vec(0, 0, 0), vec(1, 0, 0)
		local tanHalf, maxDistance, nearRadius = 1, 500, 30

		T.it("garde une pièce devant la caméra, dans le cône", function()
			T.expectEqual(Rules.inView(vec(100, 0, 50), 1, eye, forward, tanHalf, maxDistance, nearRadius), true)
		end)

		T.it("écarte une pièce derrière la caméra, hors du voisinage", function()
			T.expectEqual(Rules.inView(vec(-100, 0, 0), 1, eye, forward, tanHalf, maxDistance, nearRadius), false)
		end)

		T.it("garde une pièce derrière la caméra mais toute proche (ombres, bords)", function()
			T.expectEqual(Rules.inView(vec(-20, 0, 0), 1, eye, forward, tanHalf, maxDistance, nearRadius), true)
		end)

		T.it("écarte une pièce hors du cône ou trop loin", function()
			T.expectEqual(Rules.inView(vec(100, 0, 150), 1, eye, forward, tanHalf, maxDistance, nearRadius), false)
			T.expectEqual(Rules.inView(vec(800, 0, 0), 1, eye, forward, tanHalf, maxDistance, nearRadius), false)
		end)

		T.it("garde une grande pièce dont le centre sort du cône mais qui y entre", function()
			T.expectEqual(Rules.inView(vec(100, 0, 150), 60, eye, forward, tanHalf, maxDistance, nearRadius), true)
		end)
	end)

	T.describe("MenuSceneRules.skinLabel (#280)", function()
		T.it("nomme le skin d'origine et un skin du catalogue", function()
			T.expectEqual(Rules.skinLabel(nil), "D'ORIGINE")
			T.expectEqual(Rules.skinLabel("skin.awp.dragon_lore"), "DRAGON LORE")
			-- Nom du catalogue (#268) prioritaire sur l'id, accents compris
			T.expectEqual(Rules.skinLabel("skin.awp.orage", "RELEVÉ"), "RELEVÉ")
			T.expectEqual(Rules.skinLabel(nil, "RELEVÉ"), "D'ORIGINE")
		end)
	end)

	T.describe("MenuSceneRules.topbarShift (#306)", function()
		T.it("descend le titre sous la barre de Roblox dans une petite fenêtre", function()
			-- fenêtre de 607 px : échelle 0,843, barre de 58 px réels = 68,8 px de maquette
			local shift = Rules.topbarShift(58, 607 / 720, 46, 8)
			T.expectEqual(shift, 31)
			T.expectEqual(46 + shift >= 58 / (607 / 720) + 8, true)
		end)

		T.it("ne bouge rien quand le titre est déjà sous la barre", function()
			T.expectEqual(Rules.topbarShift(58, 1.6, 46, 8), 0)
		end)

		T.it("ne bouge rien quand la barre est masquée", function()
			T.expectEqual(Rules.topbarShift(0, 0.75, 46, 8), 0)
		end)
	end)

	T.describe("MenuSceneRules.dragSpin", function()
		T.it("tourne selon le delta et borne le tangage", function()
			local yaw, pitch = Rules.dragSpin(1, 0, 10, 20, 0.5, 3)
			T.expectEqual(yaw, 6)
			T.expectEqual(pitch, 3)
			local _, low = Rules.dragSpin(0, 0, 0, -20, 0.5, 3)
			T.expectEqual(low, -3)
		end)

		T.it("ne bouge pas sans delta (simple toucher)", function()
			local yaw, pitch = Rules.dragSpin(0.7, -0.2, 0, 0, 0.5, 3)
			T.expectEqual(yaw, 0.7)
			T.expectEqual(pitch, -0.2)
		end)
	end)

	T.describe("MenuSceneRules.stickSpin", function()
		T.it("tourne proportionnellement à l'inclinaison et au temps", function()
			local full = Rules.stickSpin(0, 0, 1, 0, 0.5, 2 * math.pi / 1.5, 1)
			T.expectEqual(near(full, math.pi * 2 / 3), true)
			local half = Rules.stickSpin(0, 0, 0.5, 0, 0.5, 2 * math.pi / 1.5, 1)
			T.expectEqual(near(half, full / 2), true)
		end)

		T.it("ne bouge pas stick au repos, tangage borné et stick haut = tangage négatif", function()
			local yaw, pitch = Rules.stickSpin(0.3, 0.1, 0, 0, 1, 5, 1)
			T.expectEqual(yaw, 0.3)
			T.expectEqual(pitch, 0.1)
			local _, up = Rules.stickSpin(0, 0, 0, 1, 1, 5, 1)
			T.expectEqual(up, -1)
		end)
	end)

	T.describe("MenuSceneRules.breathAngle", function()
		T.it("part du repos et reste faible", function()
			T.expectEqual(Rules.breathAngle(0), 0)
			T.expectEqual(near(Rules.breathAngle(Rules.BREATH_PERIOD / 4), Rules.BREATH_ANGLE), true)
			T.expectEqual(math.abs(Rules.breathAngle(1.3)) <= Rules.BREATH_ANGLE, true)
		end)
	end)
	T.describe("MenuSceneRules : cadrage de Jouer (#772, étape 3)", function()
		local layout16 = { scale = 1, x = 0, y = 0 }
		T.it("le bloc voit le FOV de référence, une fenêtre plus haute que lui en voit plus", function()
			T.expectNear(Rules.blockFov(40, 720, 1), 40)
			T.expectNear(Rules.blockFov(40, 1080, 1.5), 40)
			-- 4:3 (1024 x 768) : bloc de 576 px de haut, la fenêtre voit 768 / 576 fois plus haut
			local expected = math.deg(2 * math.atan(math.tan(math.rad(20)) * 768 / 576))
			T.expectNear(Rules.blockFov(40, 768, 0.8), expected)
		end)

		T.it("un point du bloc devient une direction de caméra (centre de la fenêtre = axe)", function()
			local x, y = Rules.blockDirection(640, 360, layout16, 1280, 720, 40)
			T.expectNear(x, 0)
			T.expectNear(y, 0)
			x, y = Rules.blockDirection(1280, 0, layout16, 1280, 720, 40)
			T.expectNear(y, math.tan(math.rad(20)), nil, "haut du bloc = demi-FOV vers le haut")
			T.expectNear(x, math.tan(math.rad(20)) * 16 / 9, nil, "bord droit")
			-- Bloc descendu de 30 px (boutons Roblox) : un point du bloc descend d'autant à l'écran
			local _, lowered = Rules.blockDirection(640, 360, { scale = 1, x = 0, y = 30 }, 1280, 720, 40)
			T.expect(lowered < 0, "le centre du bloc passe sous l'axe")
			-- 21:9 : même direction pour le même point du bloc, quelle que soit la largeur de la fenêtre
			local wideX, wideY = Rules.blockDirection(848, 90, { scale = 1.5, x = 320, y = 0 }, 2560, 1080, 40)
			local refX, refY = Rules.blockDirection(848, 90, layout16, 1280, 720, 40)
			T.expectNear(wideX, refX)
			T.expectNear(wideY, refY)
		end)

		T.it(
			"une tête de 80 px est plus loin quand elle est plus grande, plus près quand le FOV est plus étroit",
			function()
				local focal = 360 / math.tan(math.rad(20))
				T.expectNear(Rules.blockDepth(1.2, 80, 40), focal * 1.2 / 80)
				T.expect(Rules.blockDepth(1.2, 80, 30) > Rules.blockDepth(1.2, 80, 40), "téléobjectif : plus loin")
			end
		)

		T.it("toi au cadrage de Lobby.png, chaque membre du groupe derrière, décalé et plus petit", function()
			local x, y, px = Rules.lobbySlot(0)
			T.expectEqual(x, 848)
			T.expectEqual(y, 90)
			T.expectEqual(px, 80)
			x, y, px = Rules.lobbySlot(1)
			T.expectEqual(x, 788)
			T.expectEqual(y, 119)
			T.expectNear(px, 73.6)
			local _, _, third = Rules.lobbySlot(3)
			T.expect(third < px, "plus loin, plus petit")
			T.expectEqual(Rules.LOBBY_FRAME.PartyMax, 3)
		end)
	end)
end
