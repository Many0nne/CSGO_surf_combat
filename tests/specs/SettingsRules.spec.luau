return function(T, Loader)
	local Rules = Loader.new({}):require("src/client/ui/SettingsRules")

	T.describe("SettingsRules.order", function()
		T.it("range les catégories dans l'ordre de la maquette H-Reglages", function()
			-- Ordre de construction de SettingsMenu
			local built =
				{ "GÉNÉRAL", "SOURIS", "MANETTE", "MOUVEMENT", "SON", "TOUCHES", "GRAPHISMES", "VISEUR", "LUNETTE" }
			local order = Rules.order(built)
			local names = {}
			for i, index in order do
				names[i] = built[index]
			end
			T.expectEqual(
				table.concat(names, ","),
				"GÉNÉRAL,GRAPHISMES,MOUVEMENT,SOURIS,MANETTE,SON,TOUCHES,VISEUR,LUNETTE",
				"LUNETTE, hors maquette, après VISEUR"
			)
		end)

		T.it("garde à la fin une catégorie que la maquette ne connaît pas", function()
			local order = Rules.order({ "NOUVELLE", "SON", "GÉNÉRAL" })
			T.expectEqual(table.concat(order, ","), "3,2,1")
		end)
	end)

	T.describe("SettingsRules.countText", function()
		T.it("accorde « option » au singulier et au pluriel", function()
			local one, args = Rules.countText(1)
			T.expectEqual(one, "{n} option")
			T.expectEqual(args.n, 1)
			T.expectEqual((Rules.countText(7)), "{n} options")
			T.expectEqual((Rules.countText(0)), "{n} options")
		end)
	end)

	T.describe("SettingsRules.isOffValue", function()
		T.it("reconnaît les états coupés", function()
			T.expectEqual(Rules.isOffValue(false), true)
			T.expectEqual(Rules.isOffValue("off"), true)
			T.expectEqual(Rules.isOffValue(true), false)
			T.expectEqual(Rules.isOffValue("full"), false)
			T.expectEqual(Rules.isOffValue("fr"), false)
		end)
	end)

	T.describe("SettingsRules.hint", function()
		T.it("donne l'aide des touches, puis celle des choix, sinon rien", function()
			T.expectEqual(Rules.hint(true, true), Rules.HINT_KEYS)
			T.expectEqual(Rules.hint(false, true), Rules.HINT_CHOICE)
			T.expectEqual(Rules.hint(false, false), nil)
		end)
	end)

	T.describe("SettingsRules.fraction", function()
		T.it("place la poignée entre le minimum et le maximum", function()
			T.expectEqual(Rules.fraction(50, 0, 100), 0.5)
			T.expectEqual(Rules.fraction(-5, 0, 100), 0)
			T.expectEqual(Rules.fraction(150, 0, 100), 1)
			T.expectEqual(Rules.fraction(3, 3, 3), 0)
		end)
	end)
end
