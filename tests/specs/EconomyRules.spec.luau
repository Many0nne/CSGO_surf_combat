-- EconomyRules (#394, barème en dollars de #736) : valeur décroissante des kills, bot < joueur, manche jouée (AFK à 0),
-- victoire et place comptées sur les seuls humains, plafond de manche, jour UTC, bandeau de fin de manche ; scénarios
-- de la simulation de #736 (docs/economie.md, « Deux monnaies »).
return function(T, Loader)
	T.describe("EconomyRules : interrupteurs (#744, #736)", function()
		local Fresh = Loader.new({}):require("src/shared/EconomyRules")
		T.it("shop livré coupé, gains en dollars livrés actifs", function()
			T.expectEqual(Fresh.SHOP_ENABLED, false)
			T.expectEqual(Fresh.EARNING_ENABLED, true)
			T.expect(Fresh.canEarn(false, true), "gains en jouant actifs malgré le shop coupé")
			T.expectEqual(Fresh.roundBanner(12340), 12340, "« +N $ » affiché malgré le shop coupé")
		end)

		T.it("gains coupés : ni gain ni bandeau", function()
			local Off = Loader.new({}):require("src/shared/EconomyRules")
			Off.EARNING_ENABLED = false
			T.expect(not Off.canEarn(false, true))
			T.expectEqual(Off.roundBanner(12340), nil)
		end)
	end)

	T.describe("EconomyRules.shopEnabled : réouverture dans Studio seulement (#772, étape 7)", function()
		-- Cette méthode permet de charger EconomyRules avec un faux RunService (Studio ou non) et un faux Workspace portant
		-- l'attribut de debug lorsqu'un test vérifie la lecture centrale de l'interrupteur.
		local function load(studio: boolean, attribute: any)
			local workspace = {
				GetAttribute = function(_, name: string)
					return if name == "DebugShopEnabled" then attribute else nil
				end,
			}
			local runService = {
				IsStudio = function()
					return studio
				end,
			}
			return Loader.new({ RunService = runService, Workspace = workspace }):require("src/shared/EconomyRules")
		end

		T.it("hors Studio : SHOP_ENABLED seul, l'attribut de debug est ignoré", function()
			T.expectEqual(load(false, true).shopEnabled(), false)
			T.expectEqual(load(false, nil).shopEnabled(), false)
			local On = load(false, nil)
			On.SHOP_ENABLED = true
			T.expectEqual(On.shopEnabled(), true)
		end)

		T.it("dans Studio : l'attribut à true rouvre le shop, toute autre valeur non", function()
			T.expectEqual(load(true, true).shopEnabled(), true)
			T.expectEqual(load(true, nil).shopEnabled(), false)
			T.expectEqual(load(true, false).shopEnabled(), false)
			T.expectEqual(load(true, "true").shopEnabled(), false)
		end)

		T.it("services non simulés (autres specs) : SHOP_ENABLED seul, sans erreur", function()
			local Bare = Loader.new({}):require("src/shared/EconomyRules")
			T.expectEqual(Bare.shopEnabled(), false)
			Bare.SHOP_ENABLED = true
			T.expectEqual(Bare.shopEnabled(), true)
		end)
	end)

	local Economy = Loader.new({}):require("src/shared/EconomyRules")
	local idle = { reach = 0, hits = 0 }
	local alone = { humans = 0, beaten = 0 }

	-- Cette méthode permet de sommer la valeur des `n` premiers kills d'un type lorsqu'un test vérifie une manche.
	local function kills(isBot: boolean, n: number): number
		local total = 0
		for rank = 1, n do
			total += Economy.killGain(isBot, rank)
		end
		return total
	end

	T.describe("EconomyRules : kills", function()
		T.it("premier kill : joueur 2 500 $, bot 500 $ (bot < joueur)", function()
			T.expectEqual(Economy.killGain(false, 1), 2500)
			T.expectEqual(Economy.killGain(true, 1), 500)
			T.expect(Economy.killGain(true, 1) < Economy.killGain(false, 1))
		end)

		T.it("rendements décroissants : chaque kill vaut moins que le précédent, arrondi à 10 $", function()
			T.expectEqual(Economy.killGain(false, 2), 2250)
			T.expectEqual(Economy.killGain(true, 2), 430, "500 × 0,85 = 425, arrondi à la dizaine")
			for _, isBot in { false, true } do
				local previous = math.huge
				for rank = 1, 40 do
					local value = Economy.killGain(isBot, rank)
					T.expect(value <= previous, "décroissant au rang " .. rank)
					T.expectEqual(value % 10, 0, "arrondi à la dizaine")
					previous = value
				end
			end
			T.expectEqual(Economy.killGain(true, 30), 0, "le 30e bot ne rapporte plus rien")
		end)

		T.it("farmer des bots plafonne de lui-même (~3 300 $ par manche)", function()
			T.expect(kills(true, 12) < kills(true, 30), "plus de kills : un peu plus")
			T.expect(kills(true, 100) <= 3400, "jamais plus de ~3 300 $ de kills de bots")
			T.expect(kills(true, 100) - kills(true, 30) <= 30, "au-delà de 30 kills de bots : presque rien")
		end)

		T.it("rang 0 ou négatif traité comme le premier", function()
			T.expectEqual(Economy.killGain(false, 0), 2500)
		end)
	end)

	T.describe("EconomyRules : fin de manche", function()
		T.it("manche jouée : au moins un kill, ou 120 s en vie avec une activité réelle", function()
			local moving = { reach = Economy.PLAYED_MIN_REACH, hits = 0 }
			local hitting = { reach = 0, hits = 1 }
			T.expect(Economy.played(1, 0, idle), "kill : jouée, même sans activité")
			T.expect(Economy.played(0, 120, moving), "s'est éloigné de son point d'apparition")
			T.expect(Economy.played(0, 120, hitting), "a touché")
			T.expect(not Economy.played(0, 119.9, moving), "pas assez en vie")
			T.expect(not Economy.played(0, 600, idle), "AFK que personne ne tue : écarté (#401)")
			T.expect(
				not Economy.played(0, 600, { reach = Economy.PLAYED_MIN_REACH - 1, hits = 0 }),
				"juste sous le seuil de portée"
			)
			T.expectEqual(Economy.roundGain(0, 150, moving, false, alone), 5000)
		end)

		T.it("AFK : 0, même vainqueur désigné ou devant d'autres humains", function()
			T.expectEqual(Economy.roundGain(0, 600, idle, false, alone), 0)
			T.expectEqual(Economy.roundGain(0, 0, idle, true, { humans = 3, beaten = 3 }), 0)
		end)

		T.it(
			"victoire : pleine avec 3 humains adverses, au prorata en dessous, moitié seul contre des bots",
			function()
				T.expectEqual(Economy.winGain(3), 10000)
				T.expectEqual(Economy.winGain(7), 10000, "au-delà de 3 : pas plus")
				T.expectEqual(Economy.winGain(1), 5000, "un seul humain : jamais moins que contre des bots")
				T.expectEqual(Economy.winGain(2), 6670)
				T.expectEqual(Economy.winGain(0), 5000, "contre des bots seulement : moitié")
			end
		)

		T.it("place : 1 500 $ par humain battu, 3 au plus, bots jamais comptés", function()
			T.expectEqual(Economy.placeGain(0), 0)
			T.expectEqual(Economy.placeGain(2), 3000)
			T.expectEqual(Economy.placeGain(6), 4500)
			T.expectEqual(Economy.roundGain(4, 300, idle, false, { humans = 3, beaten = 2 }), 5000 + 3000)
		end)

		T.it("manche jouée + victoire + place", function()
			T.expectEqual(Economy.roundGain(3, 10, idle, true, { humans = 3, beaten = 3 }), 5000 + 10000 + 4500)
			T.expectEqual(Economy.roundGain(3, 10, idle, true, alone), 5000 + 5000)
		end)

		T.it("pas de gain en entraînement ni hors manche active", function()
			T.expect(Economy.canEarn(false, true))
			T.expect(not Economy.canEarn(true, true), "entraînement")
			T.expect(not Economy.canEarn(false, false), "hors manche")
		end)

		T.it("longueur d'un écart horizontal", function()
			T.expectEqual(Economy.horizontalLength(3, 4), 5)
			T.expectEqual(Economy.horizontalLength(0, 0), 0)
		end)
	end)

	T.describe("EconomyRules : plafond de manche (40 000 $)", function()
		T.it("écrête ce qui dépasse, jamais négatif", function()
			T.expectEqual(Economy.capRound(2500, 0), 2500)
			T.expectEqual(Economy.capRound(2500, 39000), 1000)
			T.expectEqual(Economy.capRound(5000, 40000), 0)
			T.expectEqual(Economy.capRound(5000, 45000), 0, "jamais négatif")
		end)

		T.it("une manche exceptionnelle (30 kills de joueurs, victoire) s'arrête à 40 000 $", function()
			local earned = 0
			for rank = 1, 30 do
				earned += Economy.capRound(Economy.killGain(false, rank), earned)
			end
			earned += Economy.capRound(Economy.roundGain(30, 300, idle, true, { humans = 3, beaten = 3 }), earned)
			T.expectEqual(earned, Economy.ROUND_CAP)
		end)
	end)

	-- Manches types de la simulation (#736), valeurs moyennes arrondies : l'ordre des scénarios est le contrat du barème
	T.describe("EconomyRules : scénarios de la simulation", function()
		-- Cette méthode permet de calculer une manche sans tirage (kills fixes) lorsque les scénarios sont comparés.
		local function round(botKills: number, playerKills: number, won: boolean, standing): number
			local total = kills(true, botKills) + kills(false, playerKills)
			local all = botKills + playerKills
			total += Economy.roundGain(all, 300, idle, won, standing)
			return math.min(total, Economy.ROUND_CAP)
		end

		T.it("AFK < seul contre des bots < partie moyenne < très bonne partie", function()
			local afk = Economy.roundGain(0, 300, idle, false, { humans = 3, beaten = 0 })
			local bots = round(12, 0, false, alone)
			local average = round(5, 6, false, { humans = 3, beaten = 1 })
			local great = round(8, 15, true, { humans = 3, beaten = 3 })
			T.expectEqual(afk, 0)
			T.expect(bots < average and average < great, "ordre des scénarios")
			T.expect(bots * 2 <= average, "farmer des bots seul rapporte au plus la moitié d'une partie moyenne")
			T.expect(average >= 20000, "partie moyenne : au moins une caisse basique (20 000 $)")
			T.expect(great >= 35000 and great <= Economy.ROUND_CAP, "très bonne partie : environ deux caisses")
		end)
	end)

	T.describe("EconomyRules : jour UTC (récompense du jour)", function()
		T.it("change à 00:00 UTC", function()
			local day = 20407
			T.expectEqual(Economy.day(day * 86400), day)
			T.expectEqual(Economy.day(day * 86400 + 86399), day)
			T.expectEqual(Economy.day((day + 1) * 86400), day + 1)
			T.expect(Economy.isDay(day))
			T.expect(not Economy.isDay(-1))
			T.expect(not Economy.isDay(1.5))
			T.expect(not Economy.isDay("1"))
		end)

		T.it("secondes jusqu'au prochain minuit UTC", function()
			local day = Economy.SECONDS_PER_DAY
			T.expectEqual(Economy.secondsUntilNextDay(0), day, "à minuit pile : un jour entier")
			T.expectEqual(Economy.secondsUntilNextDay(day * 5 + 3600), day - 3600)
			T.expectEqual(Economy.secondsUntilNextDay(day * 5 - 1), 1, "une seconde avant minuit")
		end)
	end)

	T.describe("EconomyRules : bandeau de fin de manche", function()
		T.it("« +N $ » seulement pour un gain positif", function()
			T.expectEqual(Economy.roundBanner(21860), 21860)
			T.expectEqual(Economy.roundBanner(0), nil, "manche sans gain : rien")
			T.expectEqual(Economy.roundBanner(nil), nil, "attribut absent : rien")
			T.expectEqual(Economy.roundBanner(-3), nil)
			T.expectEqual(Economy.roundBanner(1.5), nil)
		end)
	end)
end
