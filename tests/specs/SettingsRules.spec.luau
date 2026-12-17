-- Réglages refaits (#772, étape 4) : catégories, segments des réglages à choix, ligne unique de la molette, RETOUR selon
-- la présentation, largeurs, motifs de refus d'une touche.
return function(T, Loader)
	local loader = Loader.new()
	local Rules = loader:require("src/client/ui/SettingsRules")
	local PlayerSettings = loader:require("src/shared/PlayerSettings")

	T.describe("SettingsRules", function()
		T.it("garde les huit catégories d'avant la refonte, dans le même ordre, en casse de phrase", function()
			local expected = { "Général", "Souris", "Manette", "Mouvement", "Son", "Touches", "Graphismes", "Viseur" }
			T.expectEqual(#Rules.CATEGORIES, #expected)
			for index, name in expected do
				T.expectEqual(Rules.CATEGORIES[index], name)
			end
			T.expectEqual(Rules.CATEGORIES[Rules.CROSSHAIR_CATEGORY], "Viseur")
		end)

		T.it("montre RETOUR seulement en partie (présentation modal)", function()
			T.expectEqual(Rules.showsBack("modal"), true)
			T.expectEqual(Rules.showsBack("page"), false)
		end)

		T.it("met la molette sur une seule ligne, avec les trois valeurs sauvegardées d'avant", function()
			local values = {}
			for index, option in Rules.WHEEL_OPTIONS do
				values[index] = option.value
			end
			T.expectEqual(#values, #PlayerSettings.WHEEL_MODES)
			for _, mode in PlayerSettings.WHEEL_MODES do
				T.expect(table.find(values, mode) ~= nil, "valeur " .. mode)
			end
			-- « Vers le bas » passe à l'arme suivante comme l'ancien MOLETTE BAS (valeur « previous »)
			T.expectEqual(Rules.WHEEL_OPTIONS[1].label, "Vers le bas")
			T.expectEqual(Rules.WHEEL_OPTIONS[1].value, "previous")
			T.expectEqual(Rules.WHEEL_OPTIONS[2].value, "next")
			T.expectEqual(Rules.WHEEL_OPTIONS[3].value, "off")
		end)

		T.it("compose un réglage oui / non en deux segments, oui d'abord", function()
			local options = Rules.toggle("Activé", "Coupé")
			T.expectEqual(#options, 2)
			T.expectEqual(options[1].value, true)
			T.expectEqual(options[2].value, false)
			T.expectEqual(options[1].label, "Activé")
		end)

		T.it("garde les valeurs de l'affichage des touches", function()
			for _, option in Rules.KEY_DISPLAY_OPTIONS do
				T.expect(
					table.find({ "off", "simple", "full" }, option.value) ~= nil,
					"valeur " .. tostring(option.value)
				)
			end
		end)

		T.it("n'affiche qu'une valeur connue d'un réglage à choix", function()
			T.expectEqual(Rules.optionValue(Rules.WHEEL_OPTIONS, "next"), "next")
			T.expectEqual(Rules.optionValue(Rules.WHEEL_OPTIONS, "autre"), nil)
			T.expectEqual(Rules.optionValue(Rules.toggle("A", "B"), false), false)
			T.expectEqual(Rules.optionValue(Rules.toggle("A", "B"), nil), nil)
		end)

		T.it("donne des lignes de 54 px plus leur filet (pas de 55) sur 912 px, 732 dans Viseur", function()
			T.expectEqual(Rules.rowY(0), 0)
			T.expectEqual(Rules.rowY(3), 165)
			T.expectEqual(Rules.rowWidth(1), 912)
			T.expectEqual(Rules.rowWidth(Rules.CROSSHAIR_CATEGORY), 732)
			T.expectEqual(Rules.sliderWidth(1), 500)
			T.expectEqual(Rules.sliderWidth(Rules.CROSSHAIR_CATEGORY), 380)
		end)

		T.it("explique chaque refus de touche, et un refus inconnu", function()
			T.expectEqual(Rules.refusalText("reserved"), "Réservée au jeu")
			T.expectEqual(Rules.refusalText("hud"), "Prise par le HUD")
			T.expectEqual(Rules.refusalText("slot"), "Prise par une arme")
			T.expectEqual(Rules.refusalText("autre"), "Touche non proposée")
			T.expectEqual(Rules.refusalText(nil), "Touche non proposée")
		end)

		T.it("écrit le nom d'une arme sans capitales forcées, mots séparés", function()
			T.expectEqual(Rules.weaponName("AWP"), "AWP")
			T.expectEqual(Rules.weaponName("Karambit"), "Karambit")
			T.expectEqual(Rules.weaponName("M9Bayonet"), "M9 Bayonet")
		end)

		T.it("écrit chaque langue dans sa propre langue", function()
			T.expectEqual(Rules.LANGUAGE_NAMES.fr, "Français")
			T.expectEqual(Rules.LANGUAGE_NAMES.en, "English")
		end)
	end)
end
