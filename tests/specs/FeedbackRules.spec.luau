-- Feedback refait (#772, étape 4) : compteur sans les espaces de début et de fin, ENVOYER à partir de 10 caractères,
-- note « Encore {n} caractères ».
return function(T, Loader)
	local Rules = Loader.new():require("src/client/ui/FeedbackRules")

	T.describe("FeedbackRules", function()
		T.it("ne compte pas les espaces de début et de fin", function()
			T.expectEqual(Rules.count("   bonjour  \n"), 7)
			T.expectEqual(Rules.count(""), 0)
			T.expectEqual(Rules.count("     "), 0)
			T.expectEqual(Rules.count("a  b"), 4, "espaces du milieu comptés")
		end)

		T.it("compte une lettre accentuée pour un caractère", function()
			T.expectEqual(Rules.count("éèà"), 3)
		end)

		T.it("rend ENVOYER disponible à 10 caractères, pas avant, ni pendant un envoi", function()
			T.expectEqual(Rules.canSend("123456789", false), false)
			T.expectEqual(Rules.canSend("1234567890", false), true)
			T.expectEqual(Rules.canSend("   123456789   ", false), false, "espaces autour non comptés")
			T.expectEqual(Rules.canSend("1234567890", true), false, "envoi en cours")
		end)

		T.it("dit combien de caractères il manque, rien sur un champ vide ou assez long", function()
			local text, args = Rules.note("abc")
			T.expectEqual(text, "Encore {n} caractères")
			T.expectEqual(args and args.n, 7)
			T.expectEqual((Rules.note("")), nil)
			T.expectEqual((Rules.note("   ")), nil)
			T.expectEqual((Rules.note("1234567890")), nil)
		end)

		T.it("écrit le compteur sur 500", function()
			T.expectEqual(Rules.counterText("  salut  "), "5 / 500")
		end)
	end)
end
