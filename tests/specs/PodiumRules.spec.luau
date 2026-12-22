return function(T, Loader)
	-- UITheme crée des Font et des TweenInfo, absents sous Lune : de simples tables suffisent aux règles
	local stub = {
		new = function()
			return {}
		end,
	}
	local Rules = Loader.new({}, { Font = stub, TweenInfo = stub }):require("src/client/ui/PodiumRules")

	-- Cette méthode permet de comparer deux nombres à une tolérance près lorsqu'un calcul trigonométrique arrondit.
	local function near(a, b, eps)
		return math.abs(a - b) <= (eps or 1e-6)
	end

	T.describe("PodiumRules.scale", function()
		T.it("vaut 1 en 1920 x 1080 et suit le côté le plus contraint", function()
			T.expectEqual(Rules.scale(1920, 1080), 1)
			T.expectEqual(near(Rules.scale(2560, 1440), 4 / 3), true)
			T.expectEqual(near(Rules.scale(1366, 768), 0.7111, 1e-3), true)
			T.expectEqual(Rules.scale(2560, 1080), 1) -- 21:9 : fixée par la hauteur
			T.expectEqual(Rules.scale(1920, 1200), 1) -- 16:10 : fixée par la largeur
		end)

		T.it("reste à 1 tant que l'écran n'a pas de taille", function()
			T.expectEqual(Rules.scale(0, 0), 1)
		end)
	end)

	T.describe("PodiumRules.textSize", function()
		T.it("convertit les px CSS de la maquette selon la police", function()
			T.expectEqual((Rules.textSize(51, "display", 1)), 74) -- 51 x 1,45
			T.expectEqual((Rules.textSize(20, "body", 1)), 23) -- 20 x 1,13
		end)

		T.it("confie à une UIScale ce qui dépasse le plafond de 100", function()
			local size, grow = Rules.textSize(315, "display", 1)
			T.expectEqual(size, 100)
			T.expectEqual(near(grow, 315 * 1.45 / 100), true)
		end)

		T.it("ne relève les petits textes que sous l'échelle 0,7, sans saut", function()
			T.expectEqual(Rules.flooredCss(16, 0.75), 16)
			T.expectEqual(Rules.flooredCss(16, 0.7), 16)
			T.expectEqual(near(Rules.flooredCss(16, 0.5), 16 * 0.7 / 0.5), true)
			T.expectEqual(Rules.flooredCss(40, 0.5), 40) -- un grand texte reste tel quel
		end)
	end)

	T.describe("PodiumRules : inclinaison", function()
		T.it("décale le haut d'un élément de hauteur x tan 12°", function()
			T.expectEqual(near(Rules.skewShift(984), 209.16, 0.01), true)
		end)

		T.it("garde la largeur horizontale du parallélogramme une fois le rectangle tourné", function()
			local width = Rules.rotatedWidth(180)
			T.expectEqual(near(width / math.cos(math.rad(12)), 180), true)
		end)

		T.it("couvre tout le cadre de découpe avec le rectangle tourné", function()
			local w, h = 180, 66
			local rw, rh = Rules.rotatedWidth(w), Rules.rotatedHeight(w, h)
			-- bas du bord haut du rectangle tourné, au coin le plus bas, au-dessus du haut du cadre
			local s, c = math.sin(math.rad(12)), math.cos(math.rad(12))
			T.expectEqual(rh / 2 * c - rw / 2 * s >= h / 2, true)
		end)

		T.it("fait passer le bord gauche du bloc par son pied", function()
			local x, y = Rules.slabCenter(840, 0, 3600)
			local s, c = math.sin(math.rad(12)), math.cos(math.rad(12))
			-- milieu du bord gauche = centre - demi-largeur le long de l'axe tourné
			T.expectEqual(near(x - 1800 * c, 840), true)
			T.expectEqual(near(y - 1800 * s, 0), true)
		end)

		T.it(
			"fait passer par son pied le bord gauche d'une bande inclinée d'un autre angle (colonne du menu en partie)",
			function()
				local x, y = Rules.slabCenter(-90, 0, 3000, 8)
				local s, c = math.sin(math.rad(8)), math.cos(math.rad(8))
				T.expectEqual(near(x - 1500 * c, -90), true)
				T.expectEqual(near(y - 1500 * s, 0), true)
			end
		)

		T.it("place le mot géant à droite du bord incliné du bloc, comme la maquette", function()
			local left = Rules.outlineLeft()
			T.expectEqual(left > 840 + Rules.skewShift(984 - Rules.OUTLINE_TOP), true) -- à droite du bord, à son haut
			T.expectEqual(near(left, 1043, 2), true)
		end)
	end)

	T.describe("PodiumRules.navLeft", function()
		T.it("centre le groupe d'onglets sur l'écran, quelle que soit la largeur du solde", function()
			T.expectEqual(Rules.navLeft(1920, 730, 300, 1920 - 42 - 80 - 30), 595)
			T.expectEqual(Rules.navLeft(1920, 730, 300, 1920 - 42 - 200 - 30), 595)
			T.expectEqual(Rules.navLeft(2520, 730, 300, 2520 - 200), 895) -- 21:9 : toujours au centre
		end)

		T.it("se décale du minimum pour ne pas toucher le solde", function()
			-- groupe de 1100 px : centré il finirait à 1510, le solde commence à 1450
			T.expectEqual(Rules.navLeft(1920, 1100, 300, 1450), 350)
		end)

		T.it("laisse toujours libre la zone des boutons Roblox", function()
			T.expectEqual(Rules.navLeft(1920, 730, 700, 1800), 700)
			T.expectEqual(Rules.navLeft(1920, 1400, 300, 1450), 300) -- rien ne tient : la zone Roblox prime
		end)
	end)

	T.describe("PodiumRules.barFit", function()
		T.it("garde le niveau complet tant que tout tient", function()
			local compact, factor = Rules.barFit(1500, 1200, 250, 90)
			T.expectEqual(compact, false)
			T.expectEqual(factor, 1)
		end)

		T.it("réduit le niveau à son bloc avant de rétrécir la barre", function()
			local compact, factor = Rules.barFit(1400, 1200, 250, 90)
			T.expectEqual(compact, true)
			T.expectEqual(factor, 1)
		end)

		T.it("rétrécit la barre en dernier recours, juste assez pour tenir", function()
			local compact, factor = Rules.barFit(1200, 1200, 250, 90)
			T.expectEqual(compact, true)
			T.expectEqual(factor, 0.91)
			T.expectEqual((1200 + 90) * factor <= 1200, true)
		end)

		T.it("ne remonte pas le facteur pour un écart d'arrondi (pas d'oscillation)", function()
			local _, low = Rules.barFit(1200, 1200, 250, 90, 0.95)
			T.expectEqual(low, 0.91)
			local _, kept = Rules.barFit(1215, 1200, 250, 90, 0.91)
			T.expectEqual(kept, 0.91)
			local _, back = Rules.barFit(1500, 1200, 250, 90, 0.91)
			T.expectEqual(back, 1)
		end)

		T.it("sans niveau, ne fait que rétrécir", function()
			local compact, factor = Rules.barFit(1000, 1250, 0, 0)
			T.expectEqual(compact, false)
			T.expectEqual(factor, 0.78)
		end)
	end)

	T.describe("PodiumRules.rarityKey", function()
		T.it("garde l'id d'une rareté connue et prend d'origine sinon", function()
			T.expectEqual(Rules.rarityKey({ id = "legendary" }), "legendary")
			T.expectEqual(Rules.rarityKey(nil), "origin")
			T.expectEqual(Rules.rarityKey({ id = "mythique" }), "origin")
		end)
	end)

	T.describe("PodiumRules.panelColor", function()
		T.it("donne l'encre à 92 % posée sur le bloc, opaque", function()
			local Color3 = (require :: any)("@lune/roblox").Color3
			local color = Rules.panelColor(Color3.fromRGB(106, 46, 232), Color3.fromRGB(15, 16, 21), 0.92)
			T.expectEqual(math.floor(color.R * 255 + 0.5), 22)
			T.expectEqual(math.floor(color.G * 255 + 0.5), 18)
			T.expectEqual(math.floor(color.B * 255 + 0.5), 38)
		end)
	end)

	T.describe("PodiumRules.fitRows", function()
		T.it(
			"garde la cote de la maquette tant que tout tient, réduit sinon, sans descendre sous le minimum",
			function()
				T.expectEqual(Rules.fitRows(8, 745, 84, 56), 84)
				T.expectEqual(Rules.fitRows(12, 745, 84, 56), 62)
				T.expectEqual(Rules.fitRows(20, 745, 84, 56), 56)
				T.expectEqual(Rules.fitRows(0, 745, 84, 56), 84)
			end
		)
	end)
end
