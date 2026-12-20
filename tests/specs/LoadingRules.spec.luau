local roblox = require("@lune/roblox")

return function(T, Loader)
	local LoadingRules = Loader.new():require("src/first/LoadingRules")

	T.describe("LoadingRules.shouldRelease", function()
		T.it("attend le jeu chargé et le menu prêt", function()
			T.expectEqual(LoadingRules.shouldRelease(2, false, true), false)
			T.expectEqual(LoadingRules.shouldRelease(2, true, false), false)
			T.expectEqual(LoadingRules.shouldRelease(2, true, true), true)
		end)

		T.it("reste affiché la durée minimale même si tout est prêt", function()
			T.expectEqual(LoadingRules.shouldRelease(LoadingRules.MIN_SHOWN / 2, true, true), false)
			T.expectEqual(LoadingRules.shouldRelease(LoadingRules.MIN_SHOWN, true, true), true)
		end)

		T.it("se lève au délai maximal même si rien n'est prêt", function()
			T.expectEqual(LoadingRules.shouldRelease(LoadingRules.MAX_WAIT - 0.1, false, false), false)
			T.expectEqual(LoadingRules.shouldRelease(LoadingRules.MAX_WAIT, false, false), true)
		end)
	end)

	T.describe("LoadingRules libellés", function()
		T.it("nomme la destination d'une téléportation", function()
			T.expectEqual(LoadingRules.teleportLabel(true), LoadingRules.JOIN_LABEL)
			T.expectEqual(LoadingRules.teleportLabel(false), LoadingRules.LEAVE_LABEL)
		end)

		T.it("lit l'arrivée dans les données de téléportation de TrainingService", function()
			T.expectEqual(LoadingRules.arrivalLabel({ training = true }), LoadingRules.JOIN_LABEL)
			T.expectEqual(LoadingRules.arrivalLabel({ training = false }), LoadingRules.LEAVE_LABEL)
		end)

		T.it("nomme l'arrivée sur le serveur d'un ami (REJOINDRE du lobby, #523)", function()
			T.expectEqual(LoadingRules.arrivalLabel({ partyHost = 42 }), LoadingRules.FOLLOW_LABEL)
			T.expectEqual(LoadingRules.arrivalLabel({ partyHost = "42" }), LoadingRules.INITIAL_LABEL, "pas un nombre")
		end)

		T.it("montre le chargement sans données valides (lancement depuis le site)", function()
			T.expectEqual(LoadingRules.arrivalLabel(nil), LoadingRules.INITIAL_LABEL)
			T.expectEqual(LoadingRules.arrivalLabel({}), LoadingRules.INITIAL_LABEL)
			T.expectEqual(LoadingRules.arrivalLabel({ training = "oui" }), LoadingRules.INITIAL_LABEL)
			T.expectEqual(LoadingRules.arrivalLabel("training"), LoadingRules.INITIAL_LABEL)
		end)
	end)

	T.describe("LoadingRules traduction (#518)", function()
		T.it("garde le français pour un compte français, l'anglais sinon", function()
			T.expectEqual(LoadingRules.translate(LoadingRules.INITIAL_LABEL, "fr-fr"), "CHARGEMENT")
			T.expectEqual(LoadingRules.translate(LoadingRules.INITIAL_LABEL, "FR-CA"), "CHARGEMENT")
			T.expectEqual(LoadingRules.translate(LoadingRules.INITIAL_LABEL, "en-us"), "LOADING")
			T.expectEqual(LoadingRules.translate(LoadingRules.INITIAL_LABEL, nil), "LOADING")
			T.expectEqual(LoadingRules.translate("INCONNU", "en-us"), "INCONNU", "sans traduction : tel quel")
		end)

		T.it("traduit chaque libellé de l'écran", function()
			for _, label in
				{
					LoadingRules.INITIAL_LABEL,
					LoadingRules.JOIN_LABEL,
					LoadingRules.LEAVE_LABEL,
					LoadingRules.FOLLOW_LABEL,
				}
			do
				T.expectEqual(LoadingRules.EN[label] ~= nil, true, label)
			end
		end)

		T.it("dit la même chose que la table Locale (le scan des textes ne voit que celle-ci)", function()
			local Locale = Loader.new({}, {
				task = {
					spawn = function(f, ...)
						f(...)
					end,
				},
			}):require("src/shared/Locale")
			for fr, en in LoadingRules.EN do
				T.expectEqual(Locale.translate("en", fr), en, fr)
			end
		end)
	end)

	T.describe("LoadingRules apparence", function()
		T.it(
			"suit la charte Podium (UITheme.Podium : couleurs, polices, échelle, tailles de texte) et Motion.Shutter",
			function()
				-- TweenInfo absent de Lune : UITheme n'en fait que des constantes
				local fakeTweenInfo = {
					new = function(time)
						return { Time = time }
					end,
				}
				local globals =
					{ Color3 = roblox.Color3, Font = roblox.Font, Enum = roblox.Enum, TweenInfo = fakeTweenInfo }
				local UITheme = Loader.new({}, globals):require("src/shared/UITheme")
				local P = UITheme.Podium
				local function same(a, b)
					return math.abs(a.R - b.R) < 1e-4 and math.abs(a.G - b.G) < 1e-4 and math.abs(a.B - b.B) < 1e-4
				end
				T.expectEqual(same(LoadingRules.INK, P.Colors.Ink), true, "encre")
				T.expectEqual(same(LoadingRules.CARD, P.Colors.Card), true, "carte")
				T.expectEqual(same(LoadingRules.TEXT, P.Colors.Text), true, "texte")
				T.expectEqual(same(LoadingRules.TEXT2, P.Colors.Text2), true, "texte secondaire")
				T.expectEqual(same(LoadingRules.SIGNAL, P.Colors.Signal), true, "jaune")
				T.expectEqual(same(LoadingRules.SLAB, P.Slab.Home), true, "bloc du chargement")
				T.expectEqual(LoadingRules.SHUTTER_TIME, UITheme.Motion.Shutter.Time)
				T.expectEqual(LoadingRules.FONT_FAMILY, P.Fonts.Display.Family)
				T.expectEqual(LoadingRules.BODY_FAMILY, P.Fonts.Body.Family)
				T.expectEqual(LoadingRules.WIDTH, P.Width)
				T.expectEqual(LoadingRules.HEIGHT, P.Height)
				T.expectEqual(LoadingRules.SKEW, P.Skew)
				T.expectEqual(LoadingRules.CSS_FACTOR.display, P.CssFactor.display)
				T.expectEqual(LoadingRules.CSS_FACTOR.body, P.CssFactor.body)
				T.expectEqual(LoadingRules.MAX_TEXT, P.MaxTextSize)
				T.expectEqual(LoadingRules.MIN_TEXT, P.MinText)
				T.expectEqual(LoadingRules.FLOOR_SCALE, P.FloorScale)
			end
		)
	end)

	T.describe("LoadingRules échelle et textes", function()
		T.it("échelle fixée par le côté le plus contraint", function()
			T.expectEqual(LoadingRules.scale(1920, 1080), 1)
			T.expectEqual(LoadingRules.scale(2560, 1080), 1, "21:9 : par la hauteur")
			T.expectEqual(LoadingRules.scale(1920, 1200), 1, "16:10 : par la largeur")
			T.expectEqual(LoadingRules.scale(1366, 768), 768 / 1080)
			T.expectEqual(LoadingRules.scale(1280, 1024), 1280 / 1920, "5:4 : par la largeur")
			T.expectEqual(LoadingRules.scale(0, 0), 1)
		end)

		T.it("convertit les px de la maquette en TextSize, UIScale au-delà du plafond", function()
			local size, grow = LoadingRules.textSize(21, "display")
			T.expectEqual(size, 30)
			T.expectEqual(grow, 1)
			local big, bigGrow = LoadingRules.textSize(180, "display")
			T.expectEqual(big, 100)
			T.expect(math.abs(bigGrow - 2.61) < 1e-6, "180 x 1,45 / 100")
			T.expectEqual((LoadingRules.textSize(24, "body")), 27)
		end)

		T.it("ne descend pas sous 16 px x 0,7 à l'écran sous l'échelle 0,7", function()
			local size = LoadingRules.textSize(16, "body", 0.5)
			T.expectEqual(size, math.floor(16 * 0.7 / 0.5 * 1.13 + 0.5))
			T.expectEqual((LoadingRules.textSize(16, "body", 0.8)), (LoadingRules.textSize(16, "body", 1)))
		end)

		T.it("titre : la map en majuscules, sinon le nom du jeu", function()
			T.expectEqual(LoadingRules.title("Radoub"), "RADOUB")
			local name, isGame = LoadingRules.title(nil)
			T.expectEqual(name, LoadingRules.GAME_TITLE)
			T.expectEqual(isGame, true)
			T.expectEqual((LoadingRules.title("")), LoadingRules.GAME_TITLE)
		end)

		T.it("connaît une vignette pour chaque map du jeu", function()
			for _, name in { "Dizzy", "Radoub", "Ski2" } do
				T.expect(type(LoadingRules.THUMBNAILS[name]) == "string", name)
			end
		end)
	end)

	T.describe("LoadingRules.sweepStart", function()
		T.it("va d'un bord à l'autre puis revient, sans sortir de la barre", function()
			local seen = {}
			for step = 0, 30 do
				local first = LoadingRules.sweepStart(step)
				T.expect(first >= 1 and first + LoadingRules.SWEEP_LIT - 1 <= LoadingRules.SEGMENTS, "pas " .. step)
				table.insert(seen, first)
			end
			T.expectEqual(seen[1], 1)
			T.expectEqual(seen[8], LoadingRules.SEGMENTS - LoadingRules.SWEEP_LIT + 1, "bord droit au 8e pas")
			T.expectEqual(seen[9], seen[7], "repart vers la gauche")
			T.expectEqual(seen[15], 1, "revenu au bord gauche")
		end)
	end)
end
