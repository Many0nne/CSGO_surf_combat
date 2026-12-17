return function(T, Loader)
	local roblox = require("@lune/roblox")
	-- TweenInfo absent de Lune : UITheme n'en fait que des constantes
	local fakeTweenInfo = {
		new = function(time)
			return { Time = time }
		end,
	}
	local globals = { Color3 = roblox.Color3, Font = roblox.Font, Enum = roblox.Enum, TweenInfo = fakeTweenInfo }
	-- Même contexte pour les deux : UIKitRules et le test lisent la même instance de UITheme
	local loader = Loader.new({}, globals)
	local UIKitRules = loader:require("src/client/ui/UIKitRules")
	local UITheme = loader:require("src/shared/UITheme")
	local ShopCatalog = Loader.new():require("src/shared/ShopCatalog")
	local C = UITheme.Colors

	-- Cette méthode permet de comparer deux couleurs à l'unité RGB près lorsqu'un test lit un jeton.
	local function same(a: Color3, b: Color3): boolean
		return math.abs(a.R - b.R) < 1e-3 and math.abs(a.G - b.G) < 1e-3 and math.abs(a.B - b.B) < 1e-3
	end

	-- Cette méthode permet de vérifier une couleur RGB 0-255 lorsqu'un jeton de la spec est relu.
	local function expectRgb(color: Color3, r: number, g: number, b: number, label: string)
		T.expectEqual(same(color, roblox.Color3.fromRGB(r, g, b)), true, label)
	end

	T.describe("UITheme : jetons de la charte (#772, SPEC section 3)", function()
		T.it("couleurs nouvelles et modifiées", function()
			expectRgb(C.Accent, 242, 169, 0, "Accent")
			expectRgb(C.Bone, 243, 233, 220, "Bone")
			expectRgb(C.TextSoft, 207, 203, 196, "TextSoft")
			expectRgb(C.Ground, 21, 24, 28, "Ground")
			expectRgb(C.Night, 22, 24, 29, "Night")
			expectRgb(C.Veil, 12, 14, 18, "Veil")
			expectRgb(C.HitRed, 226, 58, 40, "HitRed")
			expectRgb(C.HitRedSoft, 255, 106, 88, "HitRedSoft")
			expectRgb(C.NeutralTint, 138, 143, 156, "NeutralTint")
		end)

		T.it("fonds de carte par rareté", function()
			expectRgb(C.CardLegendary, 76, 34, 38, "légendaire")
			expectRgb(C.CardExceptional, 56, 36, 75, "exceptionnel")
			expectRgb(C.CardRare, 34, 50, 90, "rare")
			expectRgb(C.CardCommon, 46, 50, 57, "commun")
			expectRgb(C.CardOrigin, 35, 38, 44, "d'origine")
		end)

		T.it("losanges à la couleur de la rareté du catalogue, pour chaque rareté", function()
			for _, rarity in ShopCatalog.RARITIES do
				local entry = UITheme.Rarity[rarity.id]
				T.expect(entry ~= nil, "rareté sans jeton : " .. rarity.id)
				local rgb = rarity.color
				expectRgb(entry.Diamond, rgb[1], rgb[2], rgb[3], rarity.id)
				T.expect(UIKitRules.diamondCount(rarity.id) > 0, "rareté sans losange : " .. rarity.id)
			end
		end)

		T.it("transparences des surfaces", function()
			local S = UITheme.Surface
			T.expectEqual(S.Panel, 0.40)
			T.expectEqual(S.Secondary, 0.84)
			T.expectEqual(S.Option, 0.90)
			T.expectEqual(S.Divider, 0.88)
			T.expectEqual(S.Track, 0.78)
			T.expectEqual(S.TrackInGame, 0.70)
		end)

		T.it("tailles de texte : plancher de 16 px et plafond Roblox de 100 px", function()
			for name, size in UITheme.TextSize do
				T.expect(size <= 100, name .. " dépasse 100")
			end
			for _, name in { "Detail", "Label", "Phrase", "Button", "Figure", "PageTitle", "Name", "NameHero" } do
				T.expect(UITheme.TextSize[name] >= UITheme.TextSize.Min, name .. " sous le plancher")
			end
			-- Px CSS des maquettes x 1,49 (rendu Roblox mesuré à 0,70 du CSS à l'étape 2, ajusté sur les titres à l'étape 3),
			-- plafonnés à 100
			T.expectNear(UITheme.CssText, 1.49)
			T.expectEqual(UITheme.TextSize.Detail, 24)
			T.expectEqual(UITheme.TextSize.Label, 27)
			T.expectEqual(UITheme.TextSize.Button, 36)
			T.expectEqual(UITheme.TextSize.PageTitle, 83)
			T.expectEqual(UITheme.TextSize.Name, 100)
			T.expectEqual(UITheme.TextSize.NameHero, 100)
		end)
	end)

	T.describe("UIKitRules.state", function()
		T.it("indisponible prime sur l'appui, l'appui sur le survol", function()
			T.expectEqual(UIKitRules.state(false, true, true), "disabled")
			T.expectEqual(UIKitRules.state(true, true, true), "press")
			T.expectEqual(UIKitRules.state(true, true, false), "press")
			T.expectEqual(UIKitRules.state(true, false, true), "hover")
			T.expectEqual(UIKitRules.state(true, false, false), "rest")
		end)

		T.it("échelle 0,97 à l'appui seulement", function()
			T.expectEqual(UIKitRules.scale("press"), 0.97)
			for _, state in { "rest", "hover", "disabled" } do
				T.expectEqual(UIKitRules.scale(state), 1, state)
			end
		end)
	end)

	T.describe("UIKitRules.buttonVisual", function()
		T.it("principal : ambre, survol plus clair, appui plus sombre, texte Ground", function()
			local rest = UIKitRules.buttonVisual("primary", "rest")
			T.expectEqual(same(rest.background, C.Accent), true)
			T.expectEqual(rest.backgroundTransparency, 0)
			T.expectEqual(same(rest.text, C.Ground), true)
			T.expectEqual(same(UIKitRules.buttonVisual("primary", "hover").background, C.AccentHover), true)
			local press = UIKitRules.buttonVisual("primary", "press")
			T.expectEqual(same(press.background, C.AccentPress), true)
			T.expectEqual(press.scale, 0.97)
		end)

		T.it("secondaire : os à 0,84, 0,74 au survol, 0,90 à l'appui", function()
			T.expectEqual(UIKitRules.buttonVisual("secondary", "rest").backgroundTransparency, 0.84)
			T.expectEqual(UIKitRules.buttonVisual("secondary", "hover").backgroundTransparency, 0.74)
			T.expectEqual(UIKitRules.buttonVisual("secondary", "press").backgroundTransparency, 0.90)
			T.expectEqual(same(UIKitRules.buttonVisual("secondary", "rest").text, C.Bone), true)
		end)

		T.it("indisponible : os à 0,92, texte os à 0,55, pour les deux", function()
			for _, kind in { "primary", "secondary" } do
				local v = UIKitRules.buttonVisual(kind, "disabled")
				T.expectEqual(same(v.background, C.Bone), true, kind)
				T.expectEqual(v.backgroundTransparency, 0.92, kind)
				T.expectEqual(same(v.text, C.Bone), true, kind)
				T.expectEqual(v.textTransparency, 0.55, kind)
				T.expectEqual(v.scale, 1, kind)
			end
		end)
	end)

	T.describe("UIKitRules.choiceVisual", function()
		T.it("voile à 0,40 au repos, 0,20 au survol et à l'appui", function()
			local rest = UIKitRules.choiceVisual("rest", false)
			T.expectEqual(same(rest.background, C.Veil), true)
			T.expectEqual(rest.backgroundTransparency, 0.40)
			T.expectEqual(UIKitRules.choiceVisual("hover", false).backgroundTransparency, 0.20)
			T.expectEqual(UIKitRules.choiceVisual("press", false).scale, 0.97)
		end)

		T.it("actif : aplat os, texte Ground, même survolé", function()
			for _, state in { "rest", "hover" } do
				local v = UIKitRules.choiceVisual(state, true)
				T.expectEqual(same(v.background, C.Bone), true, state)
				T.expectEqual(v.backgroundTransparency, 0, state)
				T.expectEqual(same(v.text, C.Ground), true, state)
			end
		end)

		T.it("indisponible : fond et texte à 0,6 d'opacité", function()
			local v = UIKitRules.choiceVisual("disabled", false)
			T.expectNear(v.backgroundTransparency, 1 - 0.6 * 0.6)
			T.expectNear(v.textTransparency, 0.4)
		end)
	end)

	T.describe("UIKitRules : réglage à choix, onglet, carte", function()
		T.it("option : os à 0,90 au repos, aplat os à texte Ground quand elle est choisie", function()
			T.expectEqual(UIKitRules.optionVisual("rest", false).backgroundTransparency, 0.90)
			local active = UIKitRules.optionVisual("rest", true)
			T.expectEqual(active.backgroundTransparency, 0)
			T.expectEqual(same(active.text, C.Ground), true)
		end)

		T.it("onglet : TextSoft au repos, os au survol, à l'appui et actif", function()
			T.expectEqual(same(UIKitRules.tabColor("rest", false), C.TextSoft), true)
			T.expectEqual(same(UIKitRules.tabColor("hover", false), C.Bone), true)
			T.expectEqual(same(UIKitRules.tabColor("press", false), C.Bone), true)
			T.expectEqual(same(UIKitRules.tabColor("rest", true), C.Bone), true)
		end)

		T.it("anneau de carte : opaque regardée, 0,55 au survol, absent sinon", function()
			T.expectEqual(UIKitRules.cardRing("rest", true), 0)
			T.expectEqual(UIKitRules.cardRing("hover", true), 0)
			T.expectEqual(UIKitRules.cardRing("hover", false), 0.55)
			T.expectEqual(UIKitRules.cardRing("rest", false), 1)
		end)

		T.it("losanges : 4, 3, 2, 1, aucun pour le skin d'origine", function()
			T.expectEqual(UIKitRules.diamondCount("legendary"), 4)
			T.expectEqual(UIKitRules.diamondCount("exceptional"), 3)
			T.expectEqual(UIKitRules.diamondCount("rare"), 2)
			T.expectEqual(UIKitRules.diamondCount("common"), 1)
			T.expectEqual(UIKitRules.diamondCount(nil), 0)
			T.expectEqual(UIKitRules.diamondCount("inconnue"), 0)
			T.expectEqual(UIKitRules.diamondColor(nil), nil)
		end)

		T.it("fond de carte : rareté, sinon gris d'origine", function()
			T.expectEqual(same(UIKitRules.cardBackground("legendary"), C.CardLegendary), true)
			T.expectEqual(same(UIKitRules.cardBackground("common"), C.CardCommon), true)
			T.expectEqual(same(UIKitRules.cardBackground(nil), C.CardOrigin), true)
		end)
	end)

	T.describe("UIKitRules : zone cliquable, échelle, pastille, curseur", function()
		T.it("zone cliquable portée à 44 px de côté au moins", function()
			local w, h = UIKitRules.hitSize(22, 22)
			T.expectEqual(w, 44)
			T.expectEqual(h, 44)
			w, h = UIKitRules.hitSize(220, 56)
			T.expectEqual(w, 220)
			T.expectEqual(h, 56)
		end)

		T.it("échelle des menus : min(h / 720, w / 1280), bornée à 0,6 - 1,6", function()
			T.expectNear(UIKitRules.menuScale(1280, 720), 1)
			T.expectNear(UIKitRules.menuScale(1920, 1080), 1.5)
			T.expectNear(UIKitRules.menuScale(1440, 1080), 1.125, nil, "4:3 : la largeur limite")
			T.expectNear(UIKitRules.menuScale(2560, 1080), 1.5, nil, "21:9 : la hauteur limite")
			T.expectNear(UIKitRules.menuScale(3840, 2160), 1.6, nil, "plafond")
			T.expectNear(UIKitRules.menuScale(640, 360), 0.6, nil, "plancher")
		end)

		T.it("barre du haut : x = 268 du bloc, jamais sur les boutons Roblox (#772, étape 3)", function()
			-- 16:9 : boutons Roblox jusqu'à 250 px, la barre reste à 268
			local x, y = UIKitRules.topBarPosition(UIKitRules.menuLayout(1280, 720, 58), 250)
			T.expectEqual(x, 268)
			T.expectEqual(y, 10)
			-- 21:9 : bloc centré, la barre suit le bloc
			x, y = UIKitRules.topBarPosition(UIKitRules.menuLayout(2560, 1080, 58), 250)
			T.expectEqual(x, 320 + 402)
			T.expectEqual(y, 15)
			-- 4:3 : bloc à 0,8, 268 x 0,8 = 214 tomberait sous les boutons Roblox
			x, y = UIKitRules.topBarPosition(UIKitRules.menuLayout(1024, 768, 58), 250)
			T.expectEqual(x, 258)
			T.expectEqual(y, 104)
		end)

		T.it(
			"marge des onglets : 13 si la barre tient, resserrée sur petit écran, jamais sous le plancher",
			function()
				-- PC : 7 onglets, 520 px de texte, 760 px disponibles : la barre tient à 13 (520 + 182 + 16 = 718)
				T.expectEqual(UIKitRules.tabPadding(760, 520, 7), 13)
				-- Juste à la limite : 520 + 2 x 7 x 13 + 16 = 718
				T.expectEqual(UIKitRules.tabPadding(718, 520, 7), 13)
				T.expectEqual(UIKitRules.tabPadding(717, 520, 7), 12)
				-- Téléphone : 620 px disponibles → (620 - 16 - 520) / 14 = 6
				T.expectEqual(UIKitRules.tabPadding(620, 520, 7), 6)
				-- Pas la place même au plancher : plancher (rien n'est masqué)
				T.expectEqual(UIKitRules.tabPadding(500, 520, 7), UIKitRules.TAB_PADDING_MIN)
				T.expectEqual(UIKitRules.tabPadding(500, 520, 0), UIKitRules.TAB_PADDING)
			end
		)

		T.it("la zone principale défile seulement sous l'échelle minimale", function()
			T.expectEqual(UIKitRules.menuScrolls(1280, 720), false)
			T.expectEqual(UIKitRules.menuScrolls(768, 432), false)
			T.expectEqual(UIKitRules.menuScrolls(640, 360), true)
		end)

		T.it(
			"placement du bloc : centré, sous les boutons Roblox, défilant s'il dépasse (#772, étape 2)",
			function()
				local layout = UIKitRules.menuLayout(1280, 720, 58)
				T.expectNear(layout.scale, 1)
				T.expectEqual(layout.x, 0)
				T.expectEqual(layout.y, 0, "16:9 : le contenu (y = 84) est déjà sous la barre")
				T.expectEqual(layout.scrolls, false)
				-- 4:3 : bloc de 1024 x 576 centré verticalement
				layout = UIKitRules.menuLayout(1024, 768, 58)
				T.expectNear(layout.scale, 0.8)
				T.expectEqual(layout.x, 0)
				T.expectEqual(layout.y, 96)
				-- 21:9 : bloc de 1920 centré horizontalement, les panneaux ne s'étirent pas
				layout = UIKitRules.menuLayout(2560, 1080, 58)
				T.expectNear(layout.scale, 1.5)
				T.expectEqual(layout.x, 320)
				T.expectEqual(layout.y, 0)
				-- Téléphone (844 x 390) : échelle au plancher, bloc plus haut que l'écran, descendu sous une barre de 60 px
				layout = UIKitRules.menuLayout(844, 390, 60)
				T.expectNear(layout.scale, 0.6)
				T.expectEqual(layout.y, 18, "60 + 8 - 84 x 0,6 = 17,6")
				T.expectEqual(layout.canvasHeight, 18 + 432)
				T.expectEqual(layout.scrolls, true)
			end
		)

		T.it("petit rendu : une arme bien plus longue que le cadre est coupée, une autre tient entière", function()
			local aspect = 330 / 97
			T.expectEqual(UIKitRules.smallArtCrops(5.2, 1, aspect), true, "AWP")
			T.expectEqual(UIKitRules.smallArtCrops(4.1, 1, aspect), false, "M9")
			T.expectEqual(UIKitRules.smallArtCrops(0.4, 1, aspect), false, "Karambit")
			T.expectEqual(UIKitRules.smallArtCrops(1, 0, aspect), false, "hauteur nulle")
		end)

		T.it("pastille : nombre affiché, masquée à zéro", function()
			T.expectEqual(UIKitRules.badgeText(3), "3")
			T.expectEqual(UIKitRules.badgeText(0), nil)
			T.expectEqual(UIKitRules.badgeText(-1), nil)
		end)

		T.it("curseur : fraction bornée, valeur arrondie au pas", function()
			T.expectNear(UIKitRules.sliderFraction(50, 0, 100), 0.5)
			T.expectEqual(UIKitRules.sliderFraction(150, 0, 100), 1)
			T.expectEqual(UIKitRules.sliderFraction(5, 5, 5), 0)
			T.expectNear(UIKitRules.sliderValue(0.5, 0, 100), 50)
			T.expectNear(UIKitRules.sliderValue(0.537, 0, 100, 5), 55)
			T.expectEqual(UIKitRules.sliderValue(2, 0, 100), 100)
			T.expectNear(UIKitRules.sliderValue(0.99, 0.5, 1, 0.1), 1)
		end)
	end)
end
