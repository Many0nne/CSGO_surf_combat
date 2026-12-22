-- DollarGains (#394, barème en dollars de #736) avec un portefeuille et une horloge simulés : kills crédités tout de
-- suite à la valeur de leur rang dans la manche (joueur 2 500 $, bot 500 $, chacun décroissant), manche jouée (kill, ou
-- 120 s en vie avec une activité réelle : portée ou touche, #401), victoire et place comptées sur les seuls humains en
-- fin de manche, plafond de manche, pas de plafond par jour, rien en entraînement, hors manche active ou si le solde ne
-- peut pas changer, attribut RoundDollars du bandeau.
return function(T, Loader)
	-- Cette méthode permet de simuler un Player (nom, attributs) lorsqu'un test en a besoin.
	local nextUserId = 1000
	local function makePlayer(name: string)
		nextUserId += 1
		local player = { Name = name, UserId = nextUserId, attributes = {} }
		-- Cette méthode permet de simuler Player:SetAttribute lorsque DollarGains publie les gains de la manche.
		function player.SetAttribute(self, key: string, value: any)
			self.attributes[key] = value
		end
		return player
	end

	-- Cette méthode permet de monter DollarGains sur un faux portefeuille lorsqu'un test démarre ; `opts.training`,
	-- `opts.blocked` (joueurs dont le solde ne peut pas changer), `opts.earningOff` (gains coupés).
	local function setup(opts: { training: boolean?, blocked: { any }?, earningOff: boolean? }?)
		local options = opts or {}
		local loader = Loader.new({})
		local Economy = loader:require("src/shared/EconomyRules")
		Economy.EARNING_ENABLED = not options.earningOff
		local Gains = loader:require("src/server/DollarGains")
		local env = { active = true, clock = 0, credited = {} }
		-- Cette méthode permet de savoir si le solde d'un joueur peut changer dans ce test.
		local function ready(player)
			return not (options.blocked and table.find(options.blocked, player))
		end
		Gains.init({
			training = options.training == true,
			roundActive = function()
				return env.active
			end,
			credit = function(player, amount)
				if not ready(player) then
					return nil
				end
				if amount > 0 then
					env.credited[player.Name] = (env.credited[player.Name] or 0) + amount
				end
				return amount
			end,
			clock = function()
				return env.clock
			end,
		})
		env.Gains = Gains
		env.Economy = Economy
		return env
	end

	-- Cette méthode permet de construire une position (seuls X, Y, Z sont lus) lorsqu'un test simule un déplacement.
	local function pos(x: number, z: number, y: number?)
		return { X = x, Y = y or 0, Z = z }
	end

	-- Cette méthode permet de simuler un joueur qui s'éloigne de `distance` studs en ligne droite depuis `startX` (pas
	-- de 10 studs, comme des positions acceptées par CharacterSync) lorsqu'un test a besoin d'une activité réelle.
	local function walk(env, player, character, distance: number, startX: number?)
		local x = startX or 0
		local target = x + distance
		while x < target do
			local step = math.min(10, target - x)
			env.Gains.onMove(player, character, pos(x, 0), pos(x + step, 0))
			x += step
		end
	end

	local nextId = 0
	-- Cette méthode permet de construire un participant (joueur ou bot) lorsqu'un test simule un kill ou une fin de manche.
	local function participant(player: any?)
		nextId += 1
		return { id = if player then nextId else -nextId, isBot = player == nil, player = player }
	end

	T.describe("DollarGains : gains coupés (EARNING_ENABLED)", function()
		T.it("kills, manche jouée et victoire : rien crédité, aucun RoundDollars publié", function()
			local env = setup({ earningOff = true })
			local alice = makePlayer("alice")
			local a = participant(alice)
			env.Gains.onSpawn(alice)
			env.Gains.onKill(a, participant(makePlayer("bob")))
			env.Gains.onKill(a, participant(nil))
			env.clock = 200
			walk(env, alice, nil, 300)
			env.Gains.onRoundEnd({ a }, a)
			T.expectEqual(env.credited.alice, nil, "aucun crédit")
			T.expectEqual(alice.attributes.RoundDollars, nil, "rien pour le bandeau de fin")
		end)
	end)

	T.describe("DollarGains : kills", function()
		T.it("kill sur un joueur 2 500 $, sur un bot 500 $, crédités tout de suite", function()
			local env = setup()
			local alice = makePlayer("alice")
			local a = participant(alice)
			env.Gains.onKill(a, participant(makePlayer("bob")))
			env.Gains.onKill(a, participant(nil))
			T.expectEqual(env.credited.alice, 3000)
		end)

		T.it("bot tueur, pas de tueur ou suicide : rien", function()
			local env = setup()
			local alice = makePlayer("alice")
			local a = participant(alice)
			env.Gains.onKill(participant(nil), a)
			env.Gains.onKill(nil, a)
			env.Gains.onKill(a, a)
			T.expectEqual(env.credited.alice, nil)
		end)

		T.it("hors manche active ou en entraînement : rien", function()
			local env = setup()
			local alice = makePlayer("alice")
			env.active = false
			env.Gains.onKill(participant(alice), participant(makePlayer("bob")))
			T.expectEqual(env.credited.alice, nil, "hors manche")
			local training = setup({ training = true })
			training.Gains.onKill(participant(alice), participant(makePlayer("bob")))
			T.expectEqual(training.credited.alice, nil, "entraînement")
		end)

		T.it(
			"rendements décroissants : chaque kill de la manche vaut moins, joueurs et bots comptés à part",
			function()
				local env = setup()
				local alice = makePlayer("alice")
				local a = participant(alice)
				env.Gains.onKill(a, participant(makePlayer("bob")))
				env.Gains.onKill(a, participant(nil))
				env.Gains.onKill(a, participant(makePlayer("carl")))
				env.Gains.onKill(a, participant(nil))
				-- 2 500 + 500 + 2 250 (2e joueur) + 430 (2e bot)
				T.expectEqual(env.credited.alice, 5680)
			end
		)

		T.it("quitter puis revenir dans la même manche : rang des kills et plafond gardés", function()
			local env = setup()
			-- Même UserId, autre instance de Player après le retour
			local before = makePlayer("alice")
			before.UserId = 7
			local a = participant(before)
			env.Gains.onKill(a, participant(makePlayer("bob")))
			env.Gains.forget(before)
			local after = makePlayer("alice")
			after.UserId = 7
			env.Gains.onKill(participant(after), participant(makePlayer("bob")))
			-- 2 500 puis 2 250 (2e kill de joueur de la manche), pas 2 500 de nouveau
			T.expectEqual(env.credited.alice, 4750)
			env.Gains.onRoundEnd({ participant(after) }, nil)
			env.Gains.onKill(participant(after), participant(makePlayer("bob")))
			T.expectEqual(env.credited.alice - 4750 - 5000, 2500, "la manche suivante repart du premier rang")
		end)

		T.it("une nouvelle manche repart du premier rang", function()
			local env = setup()
			local alice = makePlayer("alice")
			local a = participant(alice)
			env.Gains.onKill(a, participant(makePlayer("bob")))
			env.Gains.onKill(a, participant(makePlayer("bob")))
			env.Gains.onRoundEnd({ a }, nil)
			local before = env.credited.alice
			env.Gains.onKill(a, participant(makePlayer("bob")))
			T.expectEqual(env.credited.alice - before, 2500, "1er kill de la nouvelle manche : pleine valeur")
		end)

		T.it("farmer des bots : au-delà de 30 kills de bots, plus rien", function()
			local env = setup()
			local alice = makePlayer("alice")
			local a = participant(alice)
			for _ = 1, 30 do
				env.Gains.onKill(a, participant(nil))
			end
			local thirty = env.credited.alice
			for _ = 1, 30 do
				env.Gains.onKill(a, participant(nil))
			end
			T.expectEqual(env.credited.alice, thirty)
			T.expect(thirty < 3400, "~3 300 $ de kills de bots au plus")
		end)

		T.it("plafond de manche : 40 000 $, kills et fin de manche réunis", function()
			local env = setup()
			local alice = makePlayer("alice")
			local a = participant(alice)
			local others = {}
			local scores = { { id = a.id, isBot = false, kills = 30, deaths = 0 } }
			for i = 1, 3 do
				local other = participant(makePlayer("p" .. i))
				table.insert(others, other)
				table.insert(scores, { id = other.id, isBot = false, kills = 1, deaths = 9 })
				-- Un humain qui joue la manche (un kill de bot) compte pour la victoire et la place
				env.Gains.onKill(other, participant(nil))
			end
			for _ = 1, 30 do
				env.Gains.onKill(a, participant(makePlayer("x")))
			end
			T.expect(env.credited.alice < env.Economy.ROUND_CAP, "les kills seuls restent sous le plafond")
			env.Gains.onRoundEnd({ a, others[1], others[2], others[3] }, a, scores)
			T.expectEqual(env.credited.alice, env.Economy.ROUND_CAP)
			T.expectEqual(alice.attributes.RoundDollars, env.Economy.ROUND_CAP)
		end)
	end)

	T.describe("DollarGains : victoire et place parmi les humains", function()
		-- Cette méthode permet de construire le score d'un participant lorsqu'un test simule le classement de fin.
		local function score(p, kills: number, deaths: number)
			return { id = p.id, isBot = p.isBot, kills = kills, deaths = deaths }
		end

		T.it("partie à 4 humains et des bots : victoire pleine et place sur les 3 humains battus", function()
			local env = setup()
			local players = {}
			for _, name in { "alice", "bob", "carl", "dana" } do
				table.insert(players, participant(makePlayer(name)))
			end
			local bot = participant(nil)
			local a = players[1]
			env.Gains.onKill(a, participant(makePlayer("bob")))
			local scores = {
				score(a, 9, 1),
				score(bot, 12, 2), -- un bot devant : ne prive pas de la place, ne compte pas non plus
				score(players[2], 5, 3),
				score(players[3], 2, 4),
				score(players[4], 0, 0),
			}
			-- Les trois autres humains jouent la manche (un kill de bot chacun)
			for i = 2, 4 do
				env.Gains.onKill(players[i], participant(nil))
			end
			env.Gains.onRoundEnd({ a, bot, players[2], players[3], players[4] }, a, scores)
			-- 2 500 (kill) + 5 000 (manche) + 10 000 (victoire, 3 humains) + 4 500 (3 humains battus)
			T.expectEqual(env.credited.alice, 22000)
		end)

		T.it("place : seuls les humains finis derrière comptent, égalité parfaite non comptée", function()
			local env = setup()
			local a, b, c =
				participant(makePlayer("alice")), participant(makePlayer("bob")), participant(makePlayer("carl"))
			env.Gains.onKill(a, participant(nil))
			env.Gains.onKill(b, participant(nil))
			env.Gains.onKill(c, participant(nil))
			env.Gains.onRoundEnd({ a, b, c }, nil, { score(a, 3, 2), score(b, 3, 2), score(c, 1, 5) })
			-- 500 (bot) + 5 000 + 1 500 (carl battu ; bob à égalité)
			T.expectEqual(env.credited.alice, 7000)
		end)

		T.it("victoire avec un seul autre humain : jamais moins que contre des bots (moitié)", function()
			local env = setup()
			local a, b = participant(makePlayer("alice")), participant(makePlayer("bob"))
			env.Gains.onKill(a, participant(nil))
			env.Gains.onKill(b, participant(nil))
			env.Gains.onRoundEnd({ a, b }, a, { score(a, 1, 0), score(b, 0, 1) })
			-- 500 + 5 000 + 5 000 (moitié) + 1 500
			T.expectEqual(env.credited.alice, 12000)
		end)

		T.it("sans scores : victoire et humains présents comptés, aucune place", function()
			local env = setup()
			local a, b, c =
				participant(makePlayer("alice")), participant(makePlayer("bob")), participant(makePlayer("c"))
			env.Gains.onKill(a, participant(nil))
			env.Gains.onKill(b, participant(nil))
			env.Gains.onKill(c, participant(nil))
			env.Gains.onRoundEnd({ a, b, c }, a)
			T.expectEqual(env.credited.alice, 500 + 5000 + 6670)
		end)

		T.it("humains inactifs (3 alts AFK) : n'ajoutent ni victoire pleine ni place", function()
			local env = setup()
			local a = participant(makePlayer("alice"))
			local afk = {}
			local scores = { score(a, 1, 0) }
			for i = 1, 3 do
				local alt = participant(makePlayer("alt" .. i))
				env.Gains.onSpawn(alt.player)
				table.insert(afk, alt)
				table.insert(scores, score(alt, 0, 9))
			end
			env.Gains.onKill(a, participant(nil))
			env.clock = 300
			env.Gains.onRoundEnd({ a, afk[1], afk[2], afk[3] }, a, scores)
			-- 500 + 5 000 + 5 000 (seul contre des bots) : aucune place
			T.expectEqual(env.credited.alice, 10500)
		end)

		T.it("AFK dans une partie de joueurs : 0, même classé devant d'autres humains", function()
			local env = setup()
			local a, b = participant(makePlayer("alice")), participant(makePlayer("bob"))
			env.Gains.onSpawn(a.player)
			env.clock = 300
			env.Gains.onRoundEnd({ a, b }, nil, { score(a, 0, 0), score(b, 0, 7) })
			T.expectEqual(env.credited.alice, nil)
			T.expectEqual(a.player.attributes.RoundDollars, 0)
		end)
	end)

	T.describe("DollarGains : fin de manche", function()
		T.it("seul contre des bots : kill de bot + manche jouée + demi-victoire, 500 + 5 000 + 5 000", function()
			local env = setup()
			local alice = makePlayer("alice")
			local a = participant(alice)
			env.Gains.onSpawn(alice)
			env.Gains.onKill(a, participant(nil))
			env.Gains.onRoundEnd({ a }, a)
			T.expectEqual(env.credited.alice, 10500)
			T.expectEqual(alice.attributes.RoundDollars, 10500)
		end)

		T.it("sans kill : 120 s en vie cumulées sur plusieurs vies font une manche jouée", function()
			local env = setup()
			local alice, bob = makePlayer("alice"), makePlayer("bob")
			local a, b = participant(alice), participant(bob)
			env.Gains.onSpawn(alice)
			env.Gains.onSpawn(bob)
			walk(env, alice, nil, env.Economy.PLAYED_MIN_REACH)
			walk(env, bob, nil, env.Economy.PLAYED_MIN_REACH)
			env.clock = 70
			env.Gains.onDespawn(alice) -- mort à 70 s
			env.Gains.onDespawn(bob)
			env.clock = 75
			env.Gains.onSpawn(alice) -- réapparition
			env.clock = 125
			env.Gains.onRoundEnd({ a, b }, nil)
			T.expectEqual(env.credited.alice, 5000, "70 + 50 s en vie")
			T.expectEqual(env.credited.bob, nil, "70 s seulement : AFK écarté")
			T.expectEqual(bob.attributes.RoundDollars, 0, "manche sans gain : 0 (le bandeau n'affiche rien)")
		end)

		T.it("un corps détruit en retard n'arrête pas la vie suivante", function()
			local env = setup()
			local alice = makePlayer("alice")
			local first, second = {}, {}
			env.Gains.onSpawn(alice, first)
			env.clock = 10
			env.Gains.onSpawn(alice, second) -- réapparition, le premier corps est encore là
			env.clock = 20
			env.Gains.onDespawn(alice, first) -- corps détruit après coup : ignoré
			env.Gains.onHit(alice)
			env.clock = 125
			env.Gains.onRoundEnd({ participant(alice) }, nil)
			T.expectEqual(env.credited.alice, 5000, "10 + 115 s en vie")
		end)

		T.it("le temps passé hors manche active ne compte pas", function()
			local env = setup()
			local alice = makePlayer("alice")
			env.active = false
			env.Gains.onSpawn(alice)
			env.clock = 200
			env.active = true
			env.Gains.onRoundEnd({ participant(alice) }, nil)
			T.expectEqual(env.credited.alice, nil)
		end)

		T.it("une apparition hors manche active (bannière de fin) garde les gains affichés", function()
			local env = setup()
			local alice = makePlayer("alice")
			local a = participant(alice)
			env.Gains.onKill(a, participant(makePlayer("bob")))
			env.Gains.onRoundEnd({ a }, nil)
			T.expectEqual(alice.attributes.RoundDollars, 7500)
			env.active = false
			env.Gains.onSpawn(alice)
			T.expectEqual(alice.attributes.RoundDollars, 7500)
			env.active = true
			env.Gains.onSpawn(alice)
			T.expectEqual(alice.attributes.RoundDollars, nil, "effacé à l'apparition de la manche suivante")
		end)

		T.it("les manches repartent de zéro (kills et plafond de manche)", function()
			local env = setup()
			local alice = makePlayer("alice")
			local a = participant(alice)
			env.Gains.onKill(a, participant(makePlayer("bob")))
			env.Gains.onRoundEnd({ a }, nil)
			env.Gains.onRoundEnd({ a }, nil)
			T.expectEqual(env.credited.alice, 7500, "seconde manche sans kill ni temps en vie : rien")
		end)

		T.it("pas de plafond par jour (#736) : dix manches de suite créditées en entier", function()
			local env = setup()
			local alice = makePlayer("alice")
			local a = participant(alice)
			for _ = 1, 10 do
				env.Gains.onKill(a, participant(makePlayer("bob")))
				env.Gains.onRoundEnd({ a }, nil)
			end
			T.expectEqual(env.credited.alice, 10 * 7500)
		end)

		T.it("solde qui ne peut pas changer (sauvegarde coupée) : rien, pas d'attribut", function()
			local alice = makePlayer("alice")
			local env = setup({ blocked = { alice } })
			local a = participant(alice)
			env.Gains.onKill(a, participant(makePlayer("bob")))
			env.Gains.onRoundEnd({ a }, a)
			T.expectEqual(env.credited.alice, nil)
			T.expectEqual(alice.attributes.RoundDollars, nil)
		end)

		T.it("entraînement : pas de gain de fin de manche", function()
			local env = setup({ training = true })
			local alice = makePlayer("alice")
			local a = participant(alice)
			env.Gains.onSpawn(alice)
			env.clock = 300
			env.Gains.onRoundEnd({ a }, a)
			T.expectEqual(env.credited.alice, nil)
			T.expectEqual(alice.attributes.RoundDollars, nil)
		end)

		T.it("bots ignorés en fin de manche", function()
			local env = setup()
			local bot = participant(nil)
			env.Gains.onRoundEnd({ bot }, bot)
			T.expectEqual(next(env.credited), nil)
		end)
	end)

	T.describe("DollarGains : activité réelle (#401)", function()
		T.it("AFK sans kill, 300 s en vie, immobile ou qui tourne sur place : pas crédité", function()
			local env = setup()
			local alice = makePlayer("alice")
			local char = {}
			env.Gains.onSpawn(alice, char)
			-- Tourne sur place : positions acceptées identiques (seul le cap change)
			for _ = 1, 100 do
				env.Gains.onMove(alice, char, pos(5, 5), pos(5, 5))
			end
			-- Saute sur place : la hauteur ne compte pas
			env.Gains.onMove(alice, char, pos(5, 5), pos(5, 5, 8))
			env.clock = 300
			env.Gains.onRoundEnd({ participant(alice) }, nil)
			T.expectEqual(env.credited.alice, nil)
			T.expectEqual(alice.attributes.RoundDollars, 0)
		end)

		T.it("actif sans kill : éloigné de son point d'apparition ou touche, crédité", function()
			local env = setup()
			local alice, bob = makePlayer("alice"), makePlayer("bob")
			local a, b = participant(alice), participant(bob)
			env.Gains.onSpawn(alice)
			env.Gains.onSpawn(bob)
			walk(env, alice, nil, env.Economy.PLAYED_MIN_REACH)
			env.Gains.onHit(bob)
			env.clock = 130
			env.Gains.onRoundEnd({ a, b }, nil)
			T.expectEqual(env.credited.alice, 5000, "portée")
			T.expectEqual(env.credited.bob, 5000, "touche")
		end)

		T.it("avec un kill : crédité comme avant, sans activité ni temps en vie", function()
			local env = setup()
			local alice = makePlayer("alice")
			local a = participant(alice)
			env.Gains.onSpawn(alice)
			env.Gains.onKill(a, participant(nil))
			env.clock = 10
			env.Gains.onRoundEnd({ a }, nil)
			T.expectEqual(env.credited.alice, 5500, "500 (bot) + 5 000")
		end)

		T.it("portée juste sous le seuil : pas crédité", function()
			local env = setup()
			local alice = makePlayer("alice")
			env.Gains.onSpawn(alice)
			walk(env, alice, nil, env.Economy.PLAYED_MIN_REACH - 1)
			env.clock = 300
			env.Gains.onRoundEnd({ participant(alice) }, nil)
			T.expectEqual(env.credited.alice, nil)
		end)

		T.it("hors vie ou hors manche active : activité ignorée", function()
			local env = setup()
			local alice = makePlayer("alice")
			local first, second = {}, {}
			-- Avant toute apparition (menu) : rien
			walk(env, alice, nil, 5000)
			env.Gains.onHit(alice)
			env.Gains.onSpawn(alice, first)
			env.clock = 60
			env.Gains.onDespawn(alice, first)
			-- Mort : plus en vie, rien n'est compté
			walk(env, alice, first, 5000)
			env.Gains.onHit(alice)
			env.Gains.onSpawn(alice, second)
			-- Paquet tardif de l'ancien personnage : ignoré
			walk(env, alice, first, 5000)
			env.clock = 130
			-- Bannière de fin : manche plus active
			env.active = false
			walk(env, alice, second, 5000)
			env.Gains.onHit(alice)
			env.active = true
			env.Gains.onRoundEnd({ participant(alice) }, nil)
			T.expectEqual(env.credited.alice, nil, "130 s en vie, aucune activité comptée")
		end)

		T.it("aller-retour sur place, longtemps : la portée reste celle de l'aller, pas crédité", function()
			local env = setup()
			local alice = makePlayer("alice")
			env.Gains.onSpawn(alice)
			for _ = 1, 1000 do
				env.Gains.onMove(alice, nil, pos(0, 0), pos(5, 0))
				env.Gains.onMove(alice, nil, pos(5, 0), pos(0, 0))
			end
			env.clock = 300
			env.Gains.onRoundEnd({ participant(alice) }, nil)
			T.expectEqual(env.credited.alice, nil, "10 000 studs de chemin, 5 studs de portée")
		end)

		T.it("portée mesurée depuis le point d'apparition de chaque vie, additionnée sur les vies", function()
			local env = setup()
			local alice, bob = makePlayer("alice"), makePlayer("bob")
			local a, b = participant(alice), participant(bob)
			local first, second = {}, {}
			-- Chaque vie d'Alice s'éloigne d'un peu moins de la moitié du seuil : somme sous le seuil
			local half = env.Economy.PLAYED_MIN_REACH // 2 - 10
			-- Alice : vie 1 près de x = 0, vie 2 apparue à x = 5000 (le saut entre les deux ne compte pas)
			env.Gains.onSpawn(alice, first)
			env.Gains.onSpawn(bob)
			walk(env, alice, first, half)
			env.clock = 60
			env.Gains.onDespawn(alice, first)
			env.Gains.onSpawn(alice, second)
			walk(env, alice, second, half, 5000)
			-- Bob : une seule vie qui s'éloigne assez, puis revient à son point d'apparition
			walk(env, bob, nil, env.Economy.PLAYED_MIN_REACH)
			env.Gains.onMove(bob, nil, pos(env.Economy.PLAYED_MIN_REACH, 0), pos(0, 0))
			env.clock = 130
			env.Gains.onRoundEnd({ a, b }, nil)
			T.expectEqual(env.credited.alice, nil, "deux vies sous la moitié du seuil")
			T.expectEqual(env.credited.bob, 5000, "revenir au départ ne retire rien")
		end)

		T.it("joueur actif tué souvent : portée de ses vies additionnée, crédité", function()
			local env = setup()
			local alice = makePlayer("alice")
			local reach = env.Economy.PLAYED_MIN_REACH
			-- 4 vies de 40 s, chacune s'éloigne d'un peu plus du quart du seuil
			for life = 1, 4 do
				local char = {}
				env.Gains.onSpawn(alice, char)
				walk(env, alice, char, math.ceil(reach / 4) + 1, life * 10000)
				env.clock += 40
				env.Gains.onDespawn(alice, char)
			end
			env.Gains.onRoundEnd({ participant(alice) }, nil)
			T.expectEqual(env.credited.alice, 5000, "160 s en vie, portée cumulée au-dessus du seuil")
		end)

		T.it(
			"pas signalé ou téléportation (sans pas transmis) : n'éloigne pas, même via le paquet suivant",
			function()
				local env = setup()
				local alice = makePlayer("alice")
				env.Gains.onSpawn(alice)
				walk(env, alice, nil, 50)
				-- Noclip de 50 à 2000 signalé (journal seul) : pas transmis par CharacterSync ; le paquet propre suivant
				-- part de 2000
				env.Gains.onMove(alice, nil, pos(2000, 0), pos(2001, 0))
				env.clock = 300
				env.Gains.onRoundEnd({ participant(alice) }, nil)
				T.expectEqual(env.credited.alice, nil, "portée 51 studs")
			end
		)

		T.it("l'activité repart de zéro à chaque manche", function()
			local env = setup()
			local alice = makePlayer("alice")
			local a = participant(alice)
			env.Gains.onSpawn(alice)
			env.Gains.onHit(alice)
			env.clock = 130
			env.Gains.onRoundEnd({ a }, nil)
			T.expectEqual(env.credited.alice, 5000)
			env.Gains.onSpawn(alice)
			env.clock = 300
			env.Gains.onRoundEnd({ a }, nil)
			T.expectEqual(env.credited.alice, 5000, "seconde manche AFK : rien de plus")
		end)
	end)

	T.describe("DollarGains : bilan de manche pour le niveau de compte (#728)", function()
		-- Cette méthode permet de trouver le bilan d'un joueur parmi ceux rendus par onRoundEnd.
		local function summaryOf(summaries, player)
			for _, s in summaries do
				if s.player == player then
					return s
				end
			end
			return nil
		end

		T.it("kills par type, manche jouée et humains battus ; bots sans bilan", function()
			local env = setup()
			local a, b = participant(makePlayer("alice")), participant(makePlayer("bob"))
			local bot = participant(nil)
			env.Gains.onKill(a, b)
			env.Gains.onKill(a, bot)
			env.Gains.onKill(a, participant(nil))
			env.Gains.onKill(b, participant(nil))
			local summaries = env.Gains.onRoundEnd({ a, b, bot }, a, {
				{ id = a.id, isBot = false, kills = 3, deaths = 0 },
				{ id = b.id, isBot = false, kills = 1, deaths = 1 },
				{ id = bot.id, isBot = true, kills = 9, deaths = 0 },
			})
			T.expectEqual(#summaries, 2, "un bilan par humain")
			local s = summaryOf(summaries, a.player)
			assert(s)
			T.expectEqual(s.played, true)
			T.expectEqual(s.playerKills, 1)
			T.expectEqual(s.botKills, 2)
			T.expectEqual(s.beaten, 1, "bob battu ; le bot devant ne compte pas")
		end)

		T.it("place au classement (missions du jour, #731) : bots compris, égalité à la même place", function()
			local env = setup()
			local a, b, c =
				participant(makePlayer("alice")), participant(makePlayer("bob")), participant(makePlayer("carl"))
			local bot = participant(nil)
			local summaries = env.Gains.onRoundEnd({ a, b, c, bot }, nil, {
				{ id = a.id, isBot = false, kills = 3, deaths = 1 },
				{ id = b.id, isBot = false, kills = 3, deaths = 1 },
				{ id = bot.id, isBot = true, kills = 9, deaths = 0 },
			})
			T.expectEqual(summaryOf(summaries, a.player).rank, 2)
			T.expectEqual(summaryOf(summaries, b.player).rank, 2)
			T.expectEqual(summaryOf(summaries, c.player).rank, nil, "sans score")
		end)

		T.it(
			"primes de mise à prix (#825) : moitié moins à chaque prime du tueur, sans dollar, oubliées à la manche suivante",
			function()
				local env = setup()
				local a, b = participant(makePlayer("alice")), participant(makePlayer("bob"))
				local bot = participant(nil)
				env.Gains.onBounty(a, b)
				env.Gains.onBounty(a, b)
				env.Gains.onBounty(a, bot)
				env.Gains.onBounty(b, bot)
				env.Gains.onBounty(b, a)
				env.Gains.onBounty(bot, a)
				env.Gains.onBounty(nil, a)
				env.Gains.onBounty(a, a)
				T.expectEqual(env.credited.alice, nil, "aucun dollar")
				local summaries = env.Gains.onRoundEnd({ a, b, bot }, nil)
				T.expectEqual(summaryOf(summaries, a.player).bountyXp, 100 + 50 + 13, "joueur, joueur, bot")
				T.expectEqual(summaryOf(summaries, b.player).bountyXp, 50 + 50, "bot, joueur : rang propre à chacun")
				local nextRound = env.Gains.onRoundEnd({ a }, nil)
				T.expectEqual(summaryOf(nextRound, a.player).bountyXp, 0)
				env.Gains.onBounty(a, b)
				T.expectEqual(
					summaryOf(env.Gains.onRoundEnd({ a }, nil), a.player).bountyXp,
					100,
					"rang remis à zéro à la manche suivante"
				)
				env.active = false
				env.Gains.onBounty(a, b)
				env.active = true
				T.expectEqual(summaryOf(env.Gains.onRoundEnd({ a }, nil), a.player).bountyXp, 0, "hors manche active")
			end
		)

		T.it("place parmi les vrais joueurs (#729) : bots et AFK exclus, égalité à la même place", function()
			local env = setup()
			local a, b = participant(makePlayer("alice")), participant(makePlayer("bob"))
			local c, afk = participant(makePlayer("carl")), participant(makePlayer("afk"))
			local bot = participant(nil)
			env.Gains.onSpawn(afk.player)
			for _, killer in { a, b, c } do
				env.Gains.onKill(killer, bot)
			end
			env.clock = 300
			local summaries = env.Gains.onRoundEnd({ a, b, c, afk, bot }, nil, {
				{ id = bot.id, isBot = true, kills = 20, deaths = 0 },
				{ id = a.id, isBot = false, kills = 5, deaths = 1 },
				{ id = b.id, isBot = false, kills = 5, deaths = 1 },
				{ id = afk.id, isBot = false, kills = 4, deaths = 0 },
				{ id = c.id, isBot = false, kills = 2, deaths = 1 },
			})
			T.expectEqual(summaryOf(summaries, a.player).place, 1, "le bot devant ne compte pas")
			T.expectEqual(summaryOf(summaries, b.player).place, 1, "égalité parfaite")
			T.expectEqual(summaryOf(summaries, c.player).place, 3, "l'AFK devant ne compte pas")
			T.expectEqual(summaryOf(summaries, a.player).players, 3)
		end)

		T.it("vrais joueurs (#729) : seul avec des bots = 1 ; un adversaire parti avant la fin compte", function()
			local env = setup()
			local a, b = participant(makePlayer("alice")), participant(makePlayer("bob"))
			local score = { { id = a.id, isBot = false, kills = 1, deaths = 0 } }
			env.Gains.onKill(a, participant(nil))
			T.expectEqual(summaryOf(env.Gains.onRoundEnd({ a }, a, score), a.player).players, 1)
			env.Gains.onKill(a, b)
			env.Gains.onKill(b, a)
			env.Gains.forget(b.player)
			local s = summaryOf(env.Gains.onRoundEnd({ a }, a, score), a.player)
			T.expectEqual(s.players, 2)
			T.expectEqual(s.place, 1)
		end)

		T.it("seul contre des bots : aucun humain battu (place sans 2 vrais joueurs)", function()
			local env = setup()
			local a = participant(makePlayer("alice"))
			local bot = participant(nil)
			env.Gains.onKill(a, bot)
			local summaries = env.Gains.onRoundEnd({ a, bot }, a, {
				{ id = a.id, isBot = false, kills = 1, deaths = 0 },
				{ id = bot.id, isBot = true, kills = 0, deaths = 1 },
			})
			T.expectEqual(summaryOf(summaries, a.player).beaten, 0)
		end)

		T.it("AFK : manche non jouée ; un AFK classé derrière n'est pas un humain battu", function()
			local env = setup()
			local a, afk = participant(makePlayer("alice")), participant(makePlayer("afk"))
			env.Gains.onSpawn(afk.player)
			env.Gains.onKill(a, participant(nil))
			env.clock = 300
			local summaries = env.Gains.onRoundEnd({ a, afk }, a, {
				{ id = a.id, isBot = false, kills = 1, deaths = 0 },
				{ id = afk.id, isBot = false, kills = 0, deaths = 0 },
			})
			T.expectEqual(summaryOf(summaries, afk.player).played, false)
			T.expectEqual(summaryOf(summaries, a.player).beaten, 0)
		end)

		T.it("au plafond de dollars : le bilan compte tous les kills (l'XP continue)", function()
			local env = setup()
			local a = participant(makePlayer("alice"))
			local list = { a }
			local scores = { { id = a.id, isBot = false, kills = 40, deaths = 0 } }
			for i = 1, 3 do
				local other = participant(makePlayer("p" .. i))
				env.Gains.onKill(other, participant(nil))
				table.insert(list, other)
				table.insert(scores, { id = other.id, isBot = false, kills = 1, deaths = 9 })
			end
			for _ = 1, 40 do
				env.Gains.onKill(a, participant(makePlayer("x")))
			end
			local summaries = env.Gains.onRoundEnd(list, a, scores)
			T.expectEqual(env.credited.alice, env.Economy.ROUND_CAP, "dollars au plafond")
			T.expectEqual(summaryOf(summaries, a.player).playerKills, 40)
			T.expectEqual(summaryOf(summaries, a.player).beaten, 3)
		end)

		T.it("gains en dollars coupés : bilan rendu quand même ; entraînement : aucun bilan", function()
			local off = setup({ earningOff = true })
			local a = participant(makePlayer("alice"))
			off.Gains.onSpawn(a.player)
			off.Gains.onKill(a, participant(nil))
			off.clock = 200
			walk(off, a.player, nil, 300)
			local summaries = off.Gains.onRoundEnd({ a }, nil)
			T.expectEqual(#summaries, 1)
			T.expectEqual(summaries[1].played, true, "manche jouée comptée, gains coupés")
			T.expectEqual(summaries[1].botKills, 1, "kill compté au bilan sans dollar")
			T.expectEqual(off.credited.alice, nil, "aucun dollar")
			local training = setup({ training = true })
			local b = participant(makePlayer("bob"))
			T.expectEqual(#training.Gains.onRoundEnd({ b }, nil), 0)
		end)
	end)
end
