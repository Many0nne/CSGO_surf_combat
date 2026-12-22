return function(T, Loader)
	local Rules = Loader.new({}):require("src/client/ui/PodiumGlyphRules")
	local Glyphs = Loader.new({}):require("src/client/ui/PodiumGlyphs")

	-- Police d'essai : em de 100 px de planche, ligne de 1 em (ascendante 0,8, descendante -0,2)
	local font = {
		em = 100,
		page = 1024,
		emPerSize = 1,
		ascender = 0.8,
		descender = -0.2,
		sheets = { "rbxassetid://1" },
		glyphs = {
			A = { sheet = 1, x = 0, y = 0, w = 60, h = 90, left = -0.02, top = -0.72, advance = 0.5 },
			V = { sheet = 1, x = 70, y = 0, w = 60, h = 90, left = -0.02, top = -0.72, advance = 0.5 },
			["É"] = { sheet = 1, x = 140, y = 0, w = 50, h = 110, left = 0.03, top = -0.92, advance = 0.45 },
			[" "] = { advance = 0.25 },
			["\u{A0}"] = { advance = 0.25 },
			["…"] = { sheet = 1, x = 200, y = 0, w = 70, h = 20, left = 0, top = -0.1, advance = 0.6 },
		},
		kerning = { AV = -0.1, VA = -0.1 },
	}

	-- Cette méthode permet de comparer deux nombres à une tolérance près lorsqu'un calcul flottant arrondit.
	local function near(a, b)
		return math.abs(a - b) <= 1e-6
	end

	T.describe("PodiumGlyphRules.layout", function()
		T.it("pose chaque lettre à son avance, crénage compris, à la taille du TextSize", function()
			local layout = Rules.layout("AVA", font, 100)
			T.expectEqual(#layout.items, 3)
			-- em = 100 / (0,8 + 0,2) = 100 ; A (0,5) puis V crénée de -0,1, puis A crénée de -0,1
			T.expectEqual(near(layout.width, 130), true)
			T.expectEqual(near(layout.items[2].x, (0.4 - 0.02) * 100), true)
			T.expectEqual(near(layout.items[3].x, (0.8 - 0.02) * 100), true)
			-- Ligne de base à 0,8 em du haut, rectangle remonté de 0,72 em, taille en px de planche ramenée à l'em
			T.expectEqual(near(layout.items[1].y, 8), true)
			T.expectEqual(near(layout.items[1].w, 60), true)
			T.expectEqual(layout.items[1].rectX, 0)
			T.expectEqual(layout.height, 100)
		end)

		T.it("met tout à l'échelle du TextSize", function()
			local small = Rules.layout("AV", font, 50)
			T.expectEqual(near(small.width, 45), true)
			T.expectEqual(near(small.items[2].w, 30), true)
		end)

		T.it("donne une avance à l'espace sans poser d'image", function()
			local layout = Rules.layout("A A", font, 100)
			T.expectEqual(#layout.items, 2)
			T.expectEqual(near(layout.width, 125), true)
			T.expectEqual(near(layout.items[2].x, 75 - 2), true)
		end)

		T.it("pose les accents (UTF-8) avec leur propre rectangle", function()
			local layout = Rules.layout("ÉA", font, 100)
			T.expectEqual(layout.items[1].char, "É")
			T.expectEqual(near(layout.items[1].y, 80 - 92), true)
			T.expectEqual(near(layout.width, 95), true)
		end)

		T.it("renvoie nil si une lettre manque à la planche (repli sur le texte natif)", function()
			T.expectEqual(Rules.layout("AxA", font, 100), nil)
			T.expectEqual(Rules.covers("AxA", font), false)
			T.expectEqual(Rules.covers("AVÉ", font), true)
		end)

		T.it("accepte le texte vide", function()
			local layout = Rules.layout("", font, 100)
			T.expectEqual(#layout.items, 0)
			T.expectEqual(layout.width, 0)
		end)

		T.it("tronque à la largeur de la boîte en finissant par …", function()
			-- AVAVA = 0,5 + 4 x 0,4 = 2,1 em ; boîte de 1,6 em : AV (0,9) + … (0,6) = 1,5 tient, AVA (1,3) + … non
			local layout = Rules.layout("AVAVA", font, 100, 160)
			T.expectEqual(layout.text, "AV…")
			T.expectEqual(layout.width <= 160, true)
			-- Un texte qui tient n'est pas touché
			T.expectEqual(Rules.layout("AV", font, 100, 160).text, "AV")
		end)

		T.it("ne laisse pas d'espace avant les points de suite", function()
			local layout = Rules.layout("A AAA", font, 100, 160)
			T.expectEqual(layout.text, "A…")
			-- Espace insécable : même règle
			T.expectEqual(Rules.layout("A\u{A0}AAA", font, 100, 160).text, "A…")
		end)
	end)

	T.describe("PodiumGlyphRules.alignOffset", function()
		T.it("aligne comme un TextLabel, débordement du côté opposé", function()
			T.expectEqual(Rules.alignOffset("Left", 500, 200), 0)
			T.expectEqual(Rules.alignOffset("Center", 500, 200), 150)
			T.expectEqual(Rules.alignOffset("Right", 500, 200), 300)
			T.expectEqual(Rules.alignOffset("Bottom", 100, 120), -20)
			T.expectEqual(Rules.alignOffset("Center", 500, 700), -100)
		end)
	end)

	T.describe("PodiumGlyphs (planche générée)", function()
		T.it("couvre les titres du jeu, accents compris", function()
			for _, text in { "MIASMA", "ÉLIMINÉ", "MENU", "DIZZY", "RADOUB", "SKI2", "ÉGALITÉ", "CUIR DE CORDOUE" } do
				T.expectEqual(Rules.covers(text, Glyphs), true)
			end
			T.expectEqual(Rules.covers("abc", Glyphs), false) -- minuscules absentes : texte natif
		end)

		T.it("redonne les largeurs de GetTextBoundsAsync relevées dans Studio (TextSize 100)", function()
			-- Relevé du 2026-12-20 (#803) : largeurs entières, à 0,1 % près
			for text, width in
				{ [string.rep("H", 50)] = 2075, [string.rep("I", 50)] = 1024, [string.rep("AV", 25)] = 1728 }
			do
				T.expectEqual(math.abs(Rules.layout(text, Glyphs, 100).width - width) <= width * 0.001 + 1, true)
			end
		end)

		T.it("centre la hauteur de la police sur la ligne", function()
			-- Relevé : bas du « H » natif à 80,8 du haut d'une ligne de TextSize 100
			T.expectEqual(math.abs(Rules.baseline(100, Glyphs) - 80.8) <= 0.5, true)
			local half = table.clone(font)
			half.emPerSize = 0.5 -- em de 50 : police de 50 de haut centrée sur 100, ascendante 40
			T.expectEqual(near(Rules.baseline(100, half), 65), true)
		end)

		T.it("donne à chaque lettre dessinée un rectangle dans une planche", function()
			for char, glyph in Glyphs.glyphs do
				if glyph.sheet then
					T.expectEqual(glyph.sheet >= 1 and glyph.sheet <= #Glyphs.sheets, true)
					T.expectEqual(glyph.x + glyph.w <= Glyphs.page and glyph.y + glyph.h <= Glyphs.page, true)
				else
					T.expectEqual(char == " " or char == "\u{A0}", true)
				end
			end
		end)
	end)
end
