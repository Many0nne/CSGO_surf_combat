-- Fin de round en charte Podium (#792) : en-tête du vainqueur, compteurs du vote, état et pastille des cartes de map,
-- légende du clip de la meilleure action.
return function(T, Loader)
	local Rules = Loader.new():require("src/client/ui/RoundEndRules")
	local HUDRules = Loader.new():require("src/client/ui/HUDRules")

	-- Cette méthode permet de composer un score envoyé par RoundResult lorsqu'un test décrit une fin de manche.
	local function entry(id: number, name: string, kills: number, deaths: number, isBot: boolean?)
		return { id = id, name = name, kills = kills, deaths = deaths, isBot = isBot == true }
	end

	T.describe("RoundEndRules.headline", function()
		local scores =
			{ entry(-1, "Simone", 20, 10, true), entry(42, "manyonne", 0, 2), entry(-2, "Odette", 16, 15, true) }

		T.it("un bot vainqueur : BOT au-dessus, nom sans préfixe, kills à part", function()
			local view = HUDRules.readRoundResult({ outcome = "winner", winnerId = -1, scores = scores }, 42)
			local head = Rules.headline(view)
			T.expectEqual(head.kicker, "BOT")
			T.expectEqual(head.title, "SIMONE")
			T.expectEqual(head.subtitle, "REMPORTE LE ROUND")
			T.expectEqual(head.kills, "{n} KILLS")
			T.expectEqual(head.killsArgs and head.killsArgs.n, 20)
		end)

		T.it("le joueur local vainqueur : pas de BOT, TU REMPORTES", function()
			local mine = { entry(42, "manyonne", 1, 0), entry(-1, "Simone", 0, 1, true) }
			local view = HUDRules.readRoundResult({ outcome = "winner", winnerId = 42, scores = mine }, 42)
			local head = Rules.headline(view)
			T.expectEqual(head.kicker, nil)
			T.expectEqual(head.title, "MANYONNE")
			T.expectEqual(head.subtitle, "TU REMPORTES LE ROUND")
			T.expectEqual(head.kills, "{n} KILL")
		end)

		T.it("égalité et aucun vainqueur : titre seul", function()
			local tie = Rules.headline(HUDRules.readRoundResult({ outcome = "tie", scores = scores }, 42))
			T.expectEqual(tie.title, HUDRules.RESULT_TIE)
			T.expectEqual(tie.subtitle, nil)
			T.expectEqual(tie.kicker, nil)
			local none = Rules.headline(HUDRules.readRoundResult({ outcome = "none", scores = scores }, 42))
			T.expectEqual(none.title, HUDRules.RESULT_NONE)
			T.expectEqual(none.kills, nil)
		end)
	end)

	T.describe("RoundEndRules : compteurs du vote", function()
		T.it("« vote » au singulier jusqu'à 1, « votes » au-delà", function()
			T.expectEqual((Rules.votesText(0)), "{n} vote")
			T.expectEqual((Rules.votesText(1)), "{n} vote")
			local text, args = Rules.votesText(3)
			T.expectEqual(text, "{n} votes")
			T.expectEqual(args and args.n, 3)
		end)

		T.it("le total additionne les votes de toutes les maps", function()
			local text, args = Rules.totalText({ Dizzy = 2, Radoub = 3, Ski2 = 1 })
			T.expectEqual(text, "{n} VOTES")
			T.expectEqual(args and args.n, 6)
			T.expectEqual((Rules.totalText({ Dizzy = 1, Radoub = 0 })), "{n} VOTE")
			local _, none = Rules.totalText({})
			T.expectEqual(none and none.n, 0)
		end)

		T.it("décompte en minutes et secondes", function()
			T.expectEqual(Rules.timerText(8), "0:08")
		end)
	end)

	T.describe("RoundEndRules : cartes de map", function()
		T.it("vote ouvert : votable ou votée par le joueur", function()
			T.expectEqual(Rules.cardState("Dizzy", nil, nil), "open")
			T.expectEqual(Rules.cardState("Dizzy", "Dizzy", nil), "mine")
			T.expectEqual(Rules.cardState("Radoub", "Dizzy", nil), "open")
		end)

		T.it("vote fermé : gagnante ou perdante, quel que soit le vote du joueur", function()
			T.expectEqual(Rules.cardState("Radoub", "Dizzy", "Radoub"), "winner")
			T.expectEqual(Rules.cardState("Dizzy", "Dizzy", "Radoub"), "loser")
		end)

		T.it("pastille : VOTER, TON VOTE en jaune, rien sur les autres une fois fermé", function()
			T.expectEqual(Rules.cardTag("open", false).text, "VOTER")
			T.expectEqual(Rules.cardTag("open", false).signal, false)
			T.expectEqual(Rules.cardTag("mine", true).text, "TON VOTE")
			T.expectEqual(Rules.cardTag("mine", true).signal, true)
			T.expectEqual(Rules.cardTag("winner", true).text, "TON VOTE")
			T.expectEqual(Rules.cardTag("winner", true).signal, true)
			T.expectEqual(Rules.cardTag("winner", false).text, nil)
			T.expectEqual(Rules.cardTag("loser", true).text, "TON VOTE")
			T.expectEqual(Rules.cardTag("loser", true).signal, false, "le jaune reste à la gagnante")
			T.expectEqual(Rules.cardTag("loser", false).text, nil)
		end)

		T.it("un clic vote seulement pour une autre map, vote ouvert", function()
			T.expectEqual(Rules.castsVote("Dizzy", nil, nil), true)
			T.expectEqual(Rules.castsVote("Radoub", "Dizzy", nil), true)
			T.expectEqual(Rules.castsVote("Dizzy", "Dizzy", nil), false, "reclic : le serveur ne retire pas un vote")
			T.expectEqual(Rules.castsVote("Ski2", nil, "Radoub"), false, "vote fermé")
		end)
	end)

	T.describe("RoundEndRules.caption", function()
		T.it("un kill : BOT, nom, arme et victime avec son préfixe", function()
			local caption = Rules.caption("Marcel", true, "AWP", { { name = "Gaston", isBot = true } })
			T.expectEqual(caption.kicker, "BOT")
			T.expectEqual(caption.name, "MARCEL")
			T.expectEqual(caption.detail, "{weapon} · {victim}")
			T.expectEqual(caption.detailArgs.weapon, "AWP")
			T.expectEqual(caption.detailArgs.victim, "BOT GASTON")
		end)

		T.it("plusieurs kills : leur nombre à la place de la victime ; joueur sans BOT", function()
			local victims =
				{ { name = "A", isBot = true }, { name = "B", isBot = false }, { name = "C", isBot = true } }
			local caption = Rules.caption("manyonne", false, "Couteau", victims)
			T.expectEqual(caption.kicker, nil)
			T.expectEqual(caption.detail, "{weapon} · {n} KILLS")
			T.expectEqual(caption.detailArgs.n, 3)
			T.expectEqual(caption.detailArgs.weapon, "COUTEAU")
		end)

		T.it("sans arme : victime seule", function()
			local caption = Rules.caption("Marcel", true, "", { { name = "Gaston", isBot = false } })
			T.expectEqual(caption.detail, "{victim}")
			T.expectEqual(caption.detailArgs.victim, "GASTON")
		end)
	end)

	T.describe("RoundEndRules : fragments de caisse (#729)", function()
		T.it("texte : gain en jaune, raison d'un gain nul en gris, libellé seul sans bilan", function()
			T.expectEqual(Rules.fragmentNote({ gained = 1, crates = 0 }).text, "+{n} FRAGMENT")
			local gain = Rules.fragmentNote({ gained = 4, crates = 0 })
			T.expectEqual(gain.args.n, 4)
			T.expectEqual(gain.signal, true)
			local alone = Rules.fragmentNote({ gained = 0, crates = 0, reason = "players" })
			T.expectEqual(alone.args.n, 2)
			T.expectEqual(alone.signal, false)
			local cap = Rules.fragmentNote({ gained = 0, crates = 0, reason = "cap" })
			T.expectEqual(cap.text, "MAXIMUM DU JOUR ATTEINT")
			T.expectEqual(Rules.fragmentNote(nil).text, "FRAGMENTS")
		end)

		T.it("pastilles : une par fragment, remise à zéro après la dixième, fin sur ce qui reste", function()
			T.expectEqual(table.concat(Rules.fragmentSteps(7, 4, 0), ","), "3,4,5,6,7")
			T.expectEqual(table.concat(Rules.fragmentSteps(2, 4, 1), ","), "8,9,10,1,2")
			T.expectEqual(table.concat(Rules.fragmentSteps(0, 2, 1), ","), "8,9,10,0")
			T.expectEqual(table.concat(Rules.fragmentSteps(5, 0, 0), ","), "5", "gain nul")
			T.expectEqual(table.concat(Rules.fragmentSteps(13, 4, 0), ","), "9,10,10,10,10", "caisse différée")
			T.expectEqual(table.concat(Rules.fragmentSteps(3, 1, 1), ","), "10,3", "caisse retenue, donnée plus tard")
		end)
	end)

	T.describe("RoundEndRules.levelNote (#728)", function()
		T.it("sans passage de niveau : pas de note", function()
			T.expectEqual(Rules.levelNote(3, 3, {}), nil)
		end)

		T.it("niveau atteint, sans caisse, avec une caisse basique ou premium, ou plusieurs", function()
			local plain = Rules.levelNote(3, 4, {})
			T.expectEqual(plain.text, "NIVEAU {n} ATTEINT")
			T.expectEqual(plain.args.n, 4)
			T.expectEqual(
				Rules.levelNote(4, 5, { "basic" }).text,
				"NIVEAU {n} ATTEINT · CAISSE BASIQUE À OUVRIR AU SHOP"
			)
			T.expectEqual(
				Rules.levelNote(24, 25, { "premium" }).text,
				"NIVEAU {n} ATTEINT · CAISSE PREMIUM À OUVRIR AU SHOP"
			)
			local many = Rules.levelNote(1, 10, { "basic", "basic" })
			T.expectEqual(many.args.count, 2)
			T.expectEqual(many.args.n, 10)
		end)
	end)
end
