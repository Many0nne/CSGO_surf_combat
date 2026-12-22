-- WalletStore (#391) sur l'enregistrement de l'inventaire (#396, InventoryStore) avec un DataStore, des joueurs et une
-- horloge simulés : solde publié, gains et dépenses refusés avant le chargement, gains écrits par lots (deux serveurs,
-- lot renvoyé), débit immédiat vérifié sur le solde stocké (ordre, refus, échec d'écriture), transactions d'un même
-- joueur l'une après l'autre, enregistrement v1 sans `wallet`, départ et arrêt, solde de session de Studio.
return function(T, Loader)
	-- Cette méthode permet de simuler `task` et `os.clock` par coroutines lorsqu'un test fait avancer le temps lui-même.
	local function makeScheduler()
		local sched = { now = 0, sleepers = {} }
		-- Cette méthode permet de reprendre une coroutine lorsqu'elle démarre ou se réveille, en remontant ses erreurs.
		local function resume(co, ...)
			local ok, err = coroutine.resume(co, ...)
			if not ok then
				error(debug.traceback(co, tostring(err)), 0)
			end
		end
		sched.task = {
			spawn = function(fn, ...)
				resume(if type(fn) == "thread" then fn else coroutine.create(fn), ...)
			end,
			wait = function(seconds: number?)
				table.insert(sched.sleepers, { co = coroutine.running(), at = sched.now + (seconds or 0) })
				coroutine.yield()
			end,
			delay = function(seconds: number, fn, ...)
				local args = table.pack(...)
				local co = coroutine.create(function()
					fn(table.unpack(args, 1, args.n))
				end)
				table.insert(sched.sleepers, { co = co, at = sched.now + seconds })
			end,
		}
		-- Heure Unix simulée : midi UTC du 22/12/2026, avancée avec l'horloge (jour des missions, #731)
		sched.epoch = 20809 * 86400 + 12 * 3600
		sched.os = setmetatable({
			clock = function()
				return sched.now
			end,
			time = function()
				return math.floor(sched.epoch + sched.now)
			end,
		}, { __index = os })
		-- Cette méthode permet d'avancer l'horloge de `seconds` lorsqu'un test laisse passer le temps, en réveillant les
		-- coroutines dans l'ordre de leurs échéances.
		function sched.advance(seconds: number)
			local target = sched.now + seconds
			while true do
				local index, best = nil, nil
				for i, sleeper in sched.sleepers do
					if sleeper.at <= target and (best == nil or sleeper.at < best.at) then
						index, best = i, sleeper
					end
				end
				if not best then
					break
				end
				table.remove(sched.sleepers, index)
				sched.now = best.at
				resume(best.co)
			end
			sched.now = target
		end
		return sched
	end

	-- Cette méthode permet de copier une valeur en profondeur lorsque le faux DataStore la stocke ou la rend.
	local function deepCopy(value)
		if type(value) ~= "table" then
			return value
		end
		local copy = {}
		for k, v in value do
			copy[k] = deepCopy(v)
		end
		return copy
	end

	-- Cette méthode permet de simuler un DataStore partagé par plusieurs serveurs lorsqu'un test compte les écritures ;
	-- `latency` endort chaque requête, `failures` fait échouer les N prochaines, `commitThenFail` fait échouer les N
	-- prochaines écritures après les avoir faites (réponse perdue).
	local function makeDataStore(sched)
		local ds = { data = {}, writes = 0, latency = 0, failures = 0, commitThenFail = 0, requests = {} }
		-- Cette méthode permet d'attendre la latence simulée et d'échouer si une panne est programmée (heure de départ
		-- de chaque requête notée dans `requests`).
		local function request()
			table.insert(ds.requests, sched.now)
			if ds.latency > 0 then
				sched.task.wait(ds.latency)
			end
			if ds.failures > 0 then
				ds.failures -= 1
				error("DataStore indisponible (simulé)")
			end
		end
		-- Cette méthode permet de lire un enregistrement (copie) lorsque InventoryStore charge un joueur.
		function ds.GetAsync(_, key: string)
			request()
			return deepCopy(ds.data[key])
		end
		-- Cette méthode permet d'appliquer une fusion à un enregistrement lorsque InventoryStore écrit ; nil annule
		-- l'écriture (non comptée), comme Roblox.
		function ds.UpdateAsync(_, key: string, transform)
			request()
			local nextValue = transform(deepCopy(ds.data[key]))
			if nextValue == nil then
				return nil
			end
			ds.writes += 1
			ds.data[key] = deepCopy(nextValue)
			if ds.commitThenFail > 0 then
				ds.commitThenFail -= 1
				error("réponse perdue (simulé)")
			end
			return deepCopy(nextValue)
		end
		return ds
	end

	-- Cette méthode permet de simuler un signal Roblox (plusieurs abonnés) lorsqu'un module s'y connecte au chargement.
	local function makeSignal()
		local signal = { handlers = {} }
		function signal.Connect(_, fn)
			table.insert(signal.handlers, fn)
			return { Disconnect = function() end }
		end
		return signal
	end

	local guids = 0

	-- Cette méthode permet de monter un serveur (InventoryStore et WalletStore isolés) sur un DataStore et une horloge
	-- partagés lorsqu'un test démarre ; renvoie la façade, l'inventaire, les avertissements et de quoi faire arriver ou
	-- partir un joueur et arrêter le serveur. `options.studio` : serveur de Studio (ouverture de test des caisses).
	-- Cette méthode permet d'envelopper WalletStore pour les tests (#736) lorsqu'un serveur de test est monté : monnaie
	-- par défaut les dollars, `add` comme l'ancien gain (true si le solde peut changer et le montant est valide).
	local function walletFacade(store)
		return setmetatable({
			add = function(player, amount: number): boolean
				local credited = store.addDollars(player, amount)
				local valid = type(amount) == "number"
					and amount > 0
					and amount == math.floor(amount)
					and amount < math.huge
				return credited ~= nil and valid
			end,
			balance = function(player, currency: string?)
				return store.balance(player, currency or "dollars")
			end,
			spend = function(player, amount: number, currency: string?)
				return store.spend(player, amount, currency or "dollars")
			end,
		}, { __index = store })
	end

	local function makeServer(sched, ds, options: { studio: boolean?, shopOff: boolean?, training: boolean? }?)
		local studio = options ~= nil and options.studio == true
		local closing = nil
		local warnings = {}
		local logs = {}
		local removing = makeSignal()
		local opened = {}
		-- Tirage des caisses (#393) : valeur dans [0, 100) rendue par le faux `Random` de CrateService
		local rolls = { value = 0 }
		-- Joueurs présents sur ce serveur (Players:GetPlayerByUserId, reçus Robux de #395)
		local present = {}
		-- Réponse du faux PolicyService (#395) : `restricted` par UserId, `fail` fait échouer l'appel ; `calls` compte
		local policy = { restricted = {}, fail = false, calls = 0, latency = 0 }
		local services = {
			PolicyService = {
				GetPolicyInfoForPlayerAsync = function(_, player)
					policy.calls += 1
					if policy.latency > 0 then
						sched.task.wait(policy.latency)
					end
					if policy.fail then
						error("PolicyService indisponible (simulé)")
					end
					return { ArePaidRandomItemsRestricted = policy.restricted[player.UserId] == true }
				end,
			},
			HttpService = {
				GenerateGUID = function()
					guids += 1
					return "session-" .. guids
				end,
			},
			DataStoreService = {
				GetDataStore = function(_, name: string)
					table.insert(opened, name)
					return ds
				end,
			},
			Players = {
				PlayerRemoving = removing,
				PlayerAdded = makeSignal(),
				GetPlayerByUserId = function(_, userId: number)
					return present[userId]
				end,
			},
			RunService = {
				IsStudio = function()
					return studio
				end,
			},
			StarterPack = {
				GetChildren = function()
					return {}
				end,
			},
		}
		local loader = Loader.new(services, {
			task = sched.task,
			os = sched.os,
			warn = function(...)
				local parts = {}
				for _, v in { ... } do
					table.insert(parts, tostring(v))
				end
				table.insert(warnings, table.concat(parts, " "))
			end,
			print = function(...)
				local parts = {}
				for _, v in { ... } do
					table.insert(parts, tostring(v))
				end
				table.insert(logs, table.concat(parts, " "))
			end,
			Random = {
				new = function()
					return {
						NextNumber = function()
							return rolls.value
						end,
					}
				end,
			},
		})
		loader.globals.game = {
			GetService = function(_, name)
				return loader.game:GetService(name)
			end,
			BindToClose = function(_, fn)
				closing = fn
			end,
			CreatorType = "Group",
			CreatorId = 0,
		}
		-- Tenues retirées du jeu (#704) : les tests d'achat de tenue allument l'interrupteur sur leur exemplaire des règles
		loader:require("src/shared/InventoryRules").OUTFITS_ENABLED = true
		-- Shop masqué (#744) : idem, interrupteur du shop rallumé, sauf `options.shopOff` (cas coupé)
		loader:require("src/shared/EconomyRules").SHOP_ENABLED = not (options ~= nil and options.shopOff == true)
		local server = {
			warnings = warnings,
			logs = logs,
			opened = opened,
			rolls = rolls,
			policy = policy,
			Inventory = loader:require("src/server/InventoryStore"),
			-- Façade de test (#736) : dollars par défaut ; `add` rend true si le solde peut changer et le montant est valide
			Wallet = walletFacade(loader:require("src/server/WalletStore")),
			-- Chargé ici, hors coroutine : la lecture d'un module par Lune cède la main à son propre ordonnanceur, qu'une
			-- coroutine reprise par l'horloge simulée n'attend pas
			Crates = loader:require("src/server/CrateService"),
			Outfits = loader:require("src/server/OutfitService"),
			Receipts = loader:require("src/server/ReceiptService"),
			-- Missions du jour (#731)
			Missions = loader:require("src/server/MissionService"),
			-- Niveau de compte (#728) : XP de fin de manche et caisses de palier
			Levels = loader:require("src/server/LevelService"),
			Policy = loader:require("src/server/PaidRandomPolicy"),
			Catalog = loader:require("src/shared/ShopCatalog"),
			Rules = loader:require("src/shared/InventoryRules"),
		}
		server.Inventory.init({ Name = "EquipItem", OnServerEvent = makeSignal() }, function()
			return false
		end)
		-- Niveaux atteints signalés (#728), pour vérifier le rappel des analytics
		server.levelUps = {}
		server.Levels.init(nil, {
			onLevelUp = function(_player, applied)
				table.insert(server.levelUps, applied)
			end,
		})
		-- Missions (#731) : mesures d'un kill réglables et rappels des analytics notés
		server.kill = { airborne = false, speed = 0 }
		server.missionEvents = {}
		server.Missions.init(nil, {
			training = options ~= nil and options.training == true,
			isAirborne = function()
				return server.kill.airborne
			end,
			speedOf = function()
				return server.kill.speed
			end,
			onStarted = function(_player, mission)
				table.insert(server.missionEvents, "début " .. mission.id)
			end,
			onFinished = function(_player, mission, allDone)
				table.insert(server.missionEvents, "fin " .. mission.id .. (if allDone then " (toutes)" else ""))
			end,
			onPaid = function(_player, paid)
				table.insert(server.missionEvents, "payé " .. (paid.id or "jours passés"))
			end,
		})
		-- Cette méthode permet de faire arriver un joueur lorsqu'un test en a besoin (inscription puis chargement lancé
		-- comme init.server).
		function server.join(userId: number)
			local player = {
				UserId = userId,
				Name = "Joueur" .. userId,
				Parent = true,
				Character = nil,
				attributes = {},
				ChildAdded = makeSignal(),
			}
			-- Cette méthode permet de simuler Player:SetAttribute lorsque les stores publient un attribut.
			function player.SetAttribute(self, name: string, value: any)
				self.attributes[name] = value
			end
			-- Cette méthode permet de simuler Player:GetAttribute lorsque WalletStore lit DebugDollars.
			function player.GetAttribute(self, name: string)
				return self.attributes[name]
			end
			-- Cette méthode permet de simuler le signal d'un attribut lorsque InventoryStore suit DebugInventory (Studio).
			function player.GetAttributeChangedSignal(_self, _name: string)
				return makeSignal()
			end
			present[userId] = player
			server.Inventory.setup(player)
			-- Comme init.server : récompenses de missions dues des jours passés versées après la lecture (#731)
			sched.task.spawn(function()
				server.Inventory.load(player)
				server.Missions.settle(player)
			end)
			return player
		end
		-- Cette méthode permet de faire traiter un reçu Robux (#395) dans sa propre coroutine (il attend le chargement et
		-- l'écriture) lorsqu'un test le demande ; renvoie un état rempli à la fin (`done`, `verdict`, `why`).
		function server.receipt(userId: number, productId: number, purchaseId: string)
			local state = { done = false, verdict = nil, why = nil }
			sched.task.spawn(function()
				state.verdict, state.why, state.extra = server.Receipts.handle({
					PlayerId = userId,
					ProductId = productId,
					PurchaseId = purchaseId,
				})
				state.done = true
			end)
			return state
		end
		-- Cette méthode permet de lancer une dépense dans sa propre coroutine (elle attend l'écriture) lorsqu'un test la
		-- demande ; renvoie un état rempli à la fin (`done`, `status`).
		function server.spend(player, amount: number, currency: string?)
			local state = { done = false, status = nil }
			sched.task.spawn(function()
				state.status = server.Wallet.spend(player, amount, currency)
				state.done = true
			end)
			return state
		end
		-- Cette méthode permet de lancer une transaction dans sa propre coroutine lorsqu'un test en simule une (#393) ;
		-- renvoie un état rempli à la fin (`done`, `status`, `result`).
		function server.transact(player, op)
			local state = { done = false, status = nil, result = nil }
			sched.task.spawn(function()
				state.status, state.result = server.Inventory.transact(player, op)
				state.done = true
				state.at = sched.now
			end)
			return state
		end
		-- Cette méthode permet de lancer un achat de caisse (#393, CrateService chargé sur ce serveur) dans sa propre
		-- coroutine lorsqu'un test le demande ; renvoie un état rempli à la fin (`done`, `reply`).
		function server.buy(player, crateId: string, roll: number?)
			rolls.value = roll or 0
			local state = { done = false, reply = nil }
			sched.task.spawn(function()
				state.reply = server.Crates.buy(player, crateId)
				state.done = true
			end)
			return state
		end
		-- Cette méthode permet de lancer un achat de tenue (#543, OutfitService chargé sur ce serveur) dans sa propre
		-- coroutine lorsqu'un test le demande ; renvoie un état rempli à la fin (`done`, `reply`).
		function server.buyOutfit(player, outfitId: string)
			local state = { done = false, reply = nil }
			sched.task.spawn(function()
				state.reply = server.Outfits.buy(player, outfitId)
				state.done = true
			end)
			return state
		end
		-- Cette méthode permet d'ouvrir une caisse gratuitement (test, #332) lorsqu'un test compare avec l'achat.
		function server.open(player, crateId: string, roll: number?)
			rolls.value = roll or 0
			return server.Crates.open(player, crateId)
		end
		-- Cette méthode permet de faire partir un joueur lorsqu'un test simule sa déconnexion.
		function server.leave(player)
			player.Parent = nil
			present[player.UserId] = nil
			for _, handler in removing.handlers do
				sched.task.spawn(handler, player)
			end
		end
		-- Cette méthode permet de lancer l'arrêt du serveur lorsqu'un test simule BindToClose ; renvoie un drapeau de fin.
		function server.close()
			local state = { done = false }
			sched.task.spawn(function()
				closing()
				state.done = true
				state.at = sched.now
			end)
			return state
		end
		return server
	end

	local Wallet = Loader.new({}):require("src/shared/WalletRules")
	-- Solde d'un nouveau joueur : les soldes attendus d'un joueur sans enregistrement partent de là
	local START = Wallet.STARTING_BALANCE

	-- Cette méthode permet de poser un enregistrement de schéma 4 dans le faux DataStore lorsqu'un test part de soldes.
	local function seed(ds, userId: number, dollars: number, gems: number?, items: { string }?)
		local w = Wallet.empty()
		w.dollars = dollars
		w.gems = gems or 0
		ds.data[tostring(userId)] = { schemaVersion = 4, items = items or {}, wallet = w }
	end

	-- Cette méthode permet de lire le portefeuille stocké d'un joueur dans le faux DataStore lorsqu'un test le vérifie.
	local function storedWallet(ds, userId: number)
		local record = ds.data[tostring(userId)]
		return record and record.wallet
	end

	-- Cette méthode permet de lire le solde stocké d'une monnaie (dollars par défaut) d'un joueur lorsqu'un test le vérifie.
	local function storedBalance(ds, userId: number, currency: string?): number?
		local w = storedWallet(ds, userId)
		return w and (if currency == "gems" then w.gems else w.dollars)
	end

	-- Cette méthode permet de trouver un avertissement contenant un texte lorsqu'un test vérifie un signalement.
	local function hasWarning(server, text: string): boolean
		for _, line in server.warnings do
			if string.find(line, text, 1, true) then
				return true
			end
		end
		return false
	end

	T.describe("WalletStore : solde", function()
		T.it("nouveau joueur : solde de départ publié dans l'attribut, aucune écriture au menu", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			T.expectEqual(server.Wallet.balance(alice), START)
			T.expectEqual(alice.attributes.Dollars, START)
			sched.advance(600)
			T.expectEqual(ds.writes, 0)
		end)

		T.it("refuse gain et dépense avant la fin du chargement", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 300)
			ds.latency = 5
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			T.expectEqual(server.Wallet.balance(alice), nil, "pas encore chargé")
			T.expectEqual(alice.attributes.Dollars, nil, "pas d'attribut avant le chargement")
			T.expect(not server.Wallet.canChange(alice))
			T.expect(not server.Wallet.add(alice, 10))
			local early = server.spend(alice, 10)
			T.expect(early.done)
			T.expectEqual(early.status, "loading")
			sched.advance(5)
			T.expectEqual(server.Wallet.balance(alice), 300)
			T.expectEqual(alice.attributes.Dollars, 300)
			T.expect(server.Wallet.add(alice, 10))
			T.expectEqual(server.Wallet.balance(alice), 310)
		end)

		T.it("attributs Dollars et Gems publiés chacun avec son solde (#736)", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 120, 80)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			T.expectEqual(alice.attributes.Dollars, 120)
			T.expectEqual(alice.attributes.Gems, 80)
		end)

		T.it("refuse un montant invalide", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			for _, amount in { 0, -10, 2.5, math.huge, 0 / 0 } do
				T.expect(not server.Wallet.add(alice, amount), "gain " .. tostring(amount))
				T.expectEqual(server.spend(alice, amount).status, "invalid", "dépense " .. tostring(amount))
			end
			T.expectEqual(server.Wallet.balance(alice), START)
			T.expectEqual(ds.writes, 0)
		end)

		T.it("écrête un gain au plafond", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			T.expect(server.Wallet.add(alice, Wallet.MAX_BALANCE))
			T.expect(server.Wallet.add(alice, 5))
			T.expectEqual(server.Wallet.balance(alice), Wallet.MAX_BALANCE)
			sched.advance(10)
			T.expectEqual(storedBalance(ds, 1), Wallet.MAX_BALANCE)
		end)

		T.it("lecture en échec : solde indisponible, aucun changement ni écriture", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			ds.failures = 3
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			sched.advance(10)
			T.expectEqual(server.Wallet.balance(alice), nil)
			T.expectEqual(alice.attributes.Dollars, nil)
			T.expect(not server.Wallet.add(alice, 50))
			T.expectEqual(server.spend(alice, 5).status, "loading")
			sched.advance(600)
			T.expectEqual(ds.writes, 0)
			T.expect(hasWarning(server, "chargement impossible"))
		end)

		T.it("schéma plus récent : sauvegarde coupée, solde indisponible, enregistrement intact", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			ds.data["1"] = { schemaVersion = 99, items = {}, wallet = { future = true } }
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			T.expectEqual(server.Wallet.balance(alice), nil)
			T.expectEqual(server.spend(alice, 5).status, "loading")
			server.leave(alice)
			sched.advance(600)
			T.expectEqual(ds.writes, 0)
			T.expectEqual(ds.data["1"].schemaVersion, 99)
		end)
	end)

	T.describe("WalletStore : enregistrement de l'inventaire", function()
		T.it(
			"enregistrement v1 sans `wallet` : solde de départ, skins et équipement gardés à l'écriture",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				ds.data["1"] = {
					schemaVersion = 1,
					items = { "skin.awp.balise", "weapon.m9bayonet" },
					equipped = { knife = { weapon = "weapon.m9bayonet" } },
				}
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				T.expectEqual(server.Wallet.balance(alice), Wallet.STARTING_BALANCE)
				T.expect(server.Wallet.add(alice, 25))
				sched.advance(10)
				local record = ds.data["1"]
				T.expectEqual(record.schemaVersion, 7)
				T.expectEqual(table.concat(record.items, ","), "skin.awp.balise,weapon.m9bayonet")
				T.expectEqual(record.equipped.knife.weapon, "weapon.m9bayonet")
				T.expectEqual(record.wallet.dollars, START + 25)
			end
		)

		T.it("seul PlayerInventory_v1 est ouvert (PlayerWallet_v1 abandonné)", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			server.Wallet.add(alice, 10)
			sched.advance(10)
			server.spend(alice, 5)
			T.expect(#server.opened > 0)
			for _, name in server.opened do
				T.expectEqual(name, "PlayerInventory_v1")
			end
		end)
	end)

	T.describe("WalletStore : gains", function()
		T.it("écrit une fois peu après des gains rapprochés", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			server.Wallet.add(alice, 200)
			sched.advance(1)
			server.Wallet.add(alice, 50)
			T.expectEqual(server.Wallet.balance(alice), START + 250)
			sched.advance(10)
			T.expectEqual(ds.writes, 1, "une seule écriture pour les deux gains")
			T.expectEqual(storedWallet(ds, 1).dollars, START + 250)
			sched.advance(600)
			T.expectEqual(ds.writes, 1, "plus rien ensuite")
		end)

		T.it("deux serveurs sur le même joueur additionnent leurs gains", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 1000)
			local old = makeServer(sched, ds)
			local fresh = makeServer(sched, ds)
			local onOld = old.join(1)
			local onFresh = fresh.join(1)
			old.Wallet.add(onOld, 300)
			fresh.Wallet.add(onFresh, 50)
			fresh.leave(onFresh)
			old.leave(onOld)
			T.expectEqual(storedBalance(ds, 1), 1350)
		end)

		T.it("garde les gains après un échec et les renvoie", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			server.Wallet.add(alice, 80)
			ds.failures = 3
			sched.advance(20)
			T.expectEqual(ds.writes, 0)
			T.expect(hasWarning(server, "sauvegarde impossible"))
			T.expectEqual(server.Wallet.balance(alice), START + 80, "solde gardé en mémoire")
			sched.advance(120)
			T.expectEqual(storedBalance(ds, 1), START + 80)
		end)

		T.it(
			"six écritures en échec d'affilée : retenté toutes les 120 s (FAILED_SAVE_INTERVAL), gains écrits à la reprise (#408)",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				server.Wallet.add(alice, 60)
				ds.failures = 18 -- six écritures de trois essais
				-- Échecs à 12, 78, 144, 210 et 276 s (un nouvel essai 60 s après chacun), puis un essai toutes les 120 s
				sched.advance(300)
				-- Un gain pendant la panne n'avance pas le nouvel essai (prévu à 396 s)
				server.Wallet.add(alice, 20)
				sched.advance(90)
				T.expectEqual(ds.failures, 3, "après 5 échecs : pas de nouvel essai avant 120 s")
				sched.advance(120)
				T.expectEqual(ds.failures, 0, "sixième écriture tentée malgré les 5 échecs")
				T.expectEqual(ds.writes, 0)
				T.expectEqual(server.Wallet.balance(alice), START + 80, "gains gardés en mémoire")
				sched.advance(130)
				T.expectEqual(storedBalance(ds, 1), START + 80, "gains écrits à la reprise")
				T.expectEqual(ds.writes, 1)
			end
		)

		T.it(
			"gain arrivé pendant une écriture qui échoue : le nouvel essai attend quand même 60 s (#408)",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				server.Wallet.add(alice, 10)
				ds.failures = 3
				ds.latency = 1
				local started = #ds.requests
				-- Écriture à 6 s : essais à 6, 9 et 14 s, échec à 15 s ; gain à 8 s, pendant l'écriture
				sched.advance(8)
				server.Wallet.add(alice, 5)
				sched.advance(62)
				T.expectEqual(#ds.requests - started, 3, "pas de nouvel essai 6 s après l'échec")
				sched.advance(20)
				T.expectEqual(storedBalance(ds, 1), START + 15, "écrit 60 s après l'échec")
			end
		)

		T.it(
			"objet donné pendant une panne : écrit avec le prochain essai, sans en lancer un de plus (#408)",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				server.Wallet.add(alice, 10)
				ds.failures = 3
				-- Écriture à 6 s, échec à 12 s, nouvel essai prévu à 72 s
				sched.advance(20)
				local started = #ds.requests
				T.expect(server.Inventory.grant(alice, "weapon.m9bayonet"), "don accepté")
				sched.advance(40)
				T.expectEqual(#ds.requests, started, "pas d'essai lancé par le don")
				sched.advance(20)
				local record = ds.data["1"]
				T.expect(
					record ~= nil and table.find(record.items, "weapon.m9bayonet") ~= nil,
					"objet écrit au nouvel essai"
				)
				T.expectEqual(storedBalance(ds, 1), START + 10)
			end
		)

		T.it(
			"joueur parti, DataStore en panne : abandonné après MAX_SAVE_FAILURES échecs depuis son départ (#408)",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				server.Wallet.add(alice, 40)
				ds.failures = math.huge
				server.leave(alice)
				sched.advance(1000)
				T.expect(hasWarning(server, "sauvegarde abandonnée pour"), "abandon signalé")
				local count = #ds.requests
				sched.advance(1000)
				T.expectEqual(#ds.requests, count, "plus aucun essai après l'abandon")
			end
		)

		T.it(
			"lot renvoyé après les écritures de MAX_WRITE_MARKS - 1 autres sessions : compté une fois (#408)",
			function()
				T.expect(Wallet.MAX_WRITE_MARKS >= 20 and Wallet.MAX_WRITE_MARKS <= 50, "borne entre 20 et 50")
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				server.Wallet.add(alice, 100)
				ds.commitThenFail = 1
				-- Écrit à 6 s mais signalé en échec ; nouvel essai à 8 s
				sched.advance(7)
				local stored = storedWallet(ds, 1)
				T.expectEqual(stored.dollars, START + 100)
				-- Entre-temps, d'autres sessions (autres serveurs) écrivent la même clé
				for i = 1, Wallet.MAX_WRITE_MARKS - 1 do
					table.insert(stored.writes, { session = "autre" .. i, seq = 1 })
					stored.dollars += 1
				end
				sched.advance(20)
				T.expectEqual(
					storedBalance(ds, 1),
					START + 100 + Wallet.MAX_WRITE_MARKS - 1,
					"lot renvoyé pas recompté"
				)
				T.expectEqual(#storedWallet(ds, 1).writes, Wallet.MAX_WRITE_MARKS)
				T.expectEqual(server.Wallet.balance(alice), START + 100 + Wallet.MAX_WRITE_MARKS - 1)
			end
		)

		T.it("un lot écrit mais signalé en échec n'est pas compté deux fois", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			server.Wallet.add(alice, 100)
			ds.commitThenFail = 1
			sched.advance(20)
			T.expectEqual(storedBalance(ds, 1), START + 100)
			server.Wallet.add(alice, 1)
			sched.advance(20)
			T.expectEqual(storedBalance(ds, 1), START + 101)
			T.expectEqual(server.Wallet.balance(alice), START + 101)
		end)

		T.it("écrit au départ du joueur et à l'arrêt du serveur", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local bob = server.join(2)
			server.Wallet.add(alice, 30)
			server.Wallet.add(bob, 70)
			server.leave(alice)
			T.expectEqual(storedBalance(ds, 1), START + 30, "écrit au départ, sans attendre")
			local state = server.close()
			sched.advance(1)
			T.expect(state.done)
			T.expectEqual(storedBalance(ds, 2), START + 70, "écrit à l'arrêt")
		end)

		T.it(
			"arrêt avec le DataStore en panne : essais espacés, fini avant 30 s, transaction répondue (#408)",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				local bob = server.join(2)
				server.Wallet.add(alice, 50)
				server.Wallet.add(bob, 20)
				ds.failures = math.huge
				ds.latency = 3 -- un essai lancé juste avant closeDeadline finit après : attendu dans la marge
				local started = #ds.requests
				local state = server.close()
				-- Achat ou reçu Robux qui attend son tour derrière la sauvegarde d'arrêt d'alice
				local pending = server.transact(alice, function(record)
					return record, "fait"
				end)
				sched.advance(120)
				T.expect(state.done, "arrêt terminé")
				T.expect(state.at < 30, "arrêt fini en " .. tostring(state.at) .. " s")
				T.expect(pending.done, "transaction répondue")
				T.expectEqual(pending.status, "failed")
				T.expect(pending.at < 30, "transaction répondue en " .. tostring(pending.at) .. " s")
				-- Aucun essai ne part après closeDeadline (25 s), et ils sont espacés : 6 s entre deux écritures en échec
				-- d'un même profil, soit 10 requêtes pour 2 joueurs et la transaction (bob retenté à 21 s, pas à 15 s)
				local count = #ds.requests - started
				for i = started + 1, #ds.requests do
					T.expect(ds.requests[i] < 25, "essai lancé à " .. ds.requests[i] .. " s")
				end
				T.expectEqual(count, 10, "requêtes à l'arrêt")
				T.expect(hasWarning(server, "arrêt du serveur"), "abandon signalé")
			end
		)
	end)

	T.describe("WalletStore : dépenses", function()
		T.it("débit écrit tout de suite dans la monnaie demandée, rendu après l'écriture", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 400, 100)
			ds.latency = 1
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			sched.advance(1)
			local spend = server.spend(alice, 150)
			T.expect(not spend.done, "attend l'écriture")
			sched.advance(1)
			T.expect(spend.done)
			T.expectEqual(spend.status, "ok")
			T.expectEqual(ds.writes, 1)
			T.expectEqual(storedWallet(ds, 1).gems, 100, "gemmes intactes")
			T.expectEqual(storedWallet(ds, 1).dollars, 250)
			T.expectEqual(server.Wallet.balance(alice), 250)
			T.expectEqual(alice.attributes.Dollars, 250)
			local gems = server.spend(alice, 60, "gems")
			sched.advance(1)
			T.expectEqual(gems.status, "ok")
			T.expectEqual(storedWallet(ds, 1).gems, 40)
			T.expectEqual(alice.attributes.Gems, 40)
			local poor = server.spend(alice, 41, "gems")
			sched.advance(1)
			T.expectEqual(poor.status, "insufficient", "les dollars ne paient pas des gemmes")
		end)

		T.it("refus si le solde stocké ne suffit pas, même si la copie locale suffisait", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 400)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			-- Un autre serveur a dépensé entre-temps : le stocké n'a plus que 100
			seed(ds, 1, 100)
			local writes = ds.writes
			local spend = server.spend(alice, 300)
			T.expectEqual(spend.status, "insufficient")
			T.expectEqual(ds.writes, writes, "rien d'écrit")
			T.expectEqual(storedBalance(ds, 1), 100)
			T.expectEqual(server.Wallet.balance(alice), 100, "copie locale recalée sur le stocké")
			T.expectEqual(alice.attributes.Dollars, 100)
		end)

		T.it("compte les gains de la session pas encore écrits", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 50)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			server.Wallet.add(alice, 30)
			local spend = server.spend(alice, 70)
			T.expectEqual(spend.status, "ok")
			T.expectEqual(storedBalance(ds, 1), 10)
			sched.advance(600)
			T.expectEqual(storedBalance(ds, 1), 10, "gain pas recompté ensuite")
			T.expectEqual(server.Wallet.balance(alice), 10)
		end)

		T.it("écriture en échec : `failed`, rien débité, gains gardés", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 200)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			server.Wallet.add(alice, 10)
			ds.failures = 4 -- trois essais d'écriture, puis la lecture de vérification
			local spend = server.spend(alice, 50)
			sched.advance(10)
			T.expect(spend.done)
			T.expectEqual(spend.status, "failed")
			T.expectEqual(storedBalance(ds, 1), 200)
			T.expectEqual(server.Wallet.balance(alice), 210)
			sched.advance(120)
			T.expectEqual(storedBalance(ds, 1), 210, "gain écrit plus tard, dépense non rejouée")
		end)

		T.it("écriture passée mais signalée en échec : `ok`, débitée une seule fois", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 200)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.commitThenFail = 1
			local spend = server.spend(alice, 50)
			sched.advance(10)
			T.expectEqual(spend.status, "ok")
			T.expectEqual(storedBalance(ds, 1), 150)
			T.expectEqual(server.Wallet.balance(alice), 150)
		end)

		T.it("deux dépenses du même joueur passent l'une après l'autre : jamais sous 0", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 100)
			ds.latency = 1
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			sched.advance(1)
			local first = server.spend(alice, 60)
			local second = server.spend(alice, 60)
			sched.advance(5)
			T.expectEqual(first.status, "ok")
			T.expectEqual(second.status, "insufficient")
			T.expectEqual(storedBalance(ds, 1), 40)
		end)

		T.it("deux serveurs qui dépensent le même solde : un seul débit passe", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 100)
			local a = makeServer(sched, ds)
			local b = makeServer(sched, ds)
			local onA = a.join(1)
			local onB = b.join(1)
			T.expectEqual(a.spend(onA, 80).status, "ok")
			T.expectEqual(b.spend(onB, 80).status, "insufficient")
			T.expectEqual(storedBalance(ds, 1), 20)
		end)
	end)

	T.describe("InventoryStore.transact (#396)", function()
		T.it("débit et objet dans la même écriture, inventaire publié", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 500)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local state = server.transact(alice, function(record)
				local w = Wallet.debit(record.wallet, 300, "dollars")
				if not w then
					return nil, "insufficient"
				end
				record.wallet = w
				table.insert(record.items, "skin.awp.balise")
				return record, "skin.awp.balise"
			end)
			T.expectEqual(state.status, "ok")
			T.expectEqual(state.result, "skin.awp.balise")
			T.expectEqual(ds.writes, 1)
			T.expectEqual(storedBalance(ds, 1), 200)
			T.expectEqual(ds.data["1"].items[1], "skin.awp.balise")
			T.expect(server.Inventory.owned(alice)["skin.awp.balise"], "possédé tout de suite")
			T.expect(string.find(alice.attributes.OwnedItems, "skin.awp.balise", 1, true) ~= nil)
		end)

		T.it("transaction refusée : rien ne change (stocké, solde, inventaire)", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 50, 0, { "weapon.m9bayonet" })
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local before = deepCopy(ds.data["1"])
			local state = server.transact(alice, function(record)
				local w, reason = Wallet.debit(record.wallet, 300, "dollars")
				if not w then
					return nil, reason
				end
				record.wallet = w
				table.insert(record.items, "skin.awp.balise")
				return record, nil
			end)
			T.expectEqual(state.status, "rejected")
			T.expectEqual(state.result, "insufficient")
			T.expectEqual(ds.writes, 0)
			T.expectEqual(storedBalance(ds, 1), before.wallet.dollars)
			T.expectEqual(#ds.data["1"].items, 1)
			T.expectEqual(server.Wallet.balance(alice), 50)
			T.expect(not server.Inventory.owned(alice)["skin.awp.balise"])
			sched.advance(600)
			T.expectEqual(ds.writes, 0, "rien à écrire ensuite")
		end)

		T.it("attend l'écriture en cours du joueur (sauvegarde des gains) avant de partir", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0)
			ds.latency = 2
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			sched.advance(2)
			server.Wallet.add(alice, 40)
			sched.advance(6) -- la sauvegarde des gains part (2 s de latence)
			local spend = server.spend(alice, 40)
			T.expect(not spend.done)
			sched.advance(10)
			T.expectEqual(spend.status, "ok")
			T.expectEqual(storedBalance(ds, 1), 0)
			T.expectEqual(ds.writes, 2)
		end)
	end)

	T.describe("InventoryStore.transact : changements pendant l'écriture (#396)", function()
		-- Cette méthode permet de construire l'opération d'un achat refusé faute de solde lorsqu'un test simule un refus.
		local function tooExpensive(record)
			local w, reason = Wallet.debit(record.wallet, 10_000, "dollars")
			if not w then
				return nil, reason
			end
			record.wallet = w
			return record, nil
		end

		T.it("un item obtenu pendant une transaction refusée est quand même écrit ensuite", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 10)
			ds.latency = 1
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			sched.advance(1)
			local state = server.transact(alice, tooExpensive)
			T.expect(server.Inventory.grant(alice, "weapon.m9bayonet"), "don accepté pendant l'écriture")
			server.Wallet.add(alice, 5)
			sched.advance(2)
			T.expectEqual(state.status, "rejected")
			sched.advance(30)
			T.expect(table.find(ds.data["1"].items, "weapon.m9bayonet") ~= nil, "item écrit")
			T.expectEqual(storedBalance(ds, 1), 15, "gain écrit")
		end)

		T.it("transaction réussie : items de la session réunis à ceux écrits, objet acheté possédé", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 500)
			ds.latency = 1
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			sched.advance(1)
			local state = server.transact(alice, function(record)
				local w = Wallet.debit(record.wallet, 100, "dollars")
				if not w then
					return nil, "insufficient"
				end
				record.wallet = w
				table.insert(record.items, "skin.awp.balise")
				return record, nil
			end)
			T.expect(server.Inventory.grant(alice, "weapon.m9bayonet"), "don accepté pendant l'écriture")
			sched.advance(2)
			T.expectEqual(state.status, "ok")
			local owned = server.Inventory.owned(alice)
			T.expect(owned["weapon.m9bayonet"], "item donné pendant l'écriture gardé")
			T.expect(owned["skin.awp.balise"], "objet acheté possédé")
			sched.advance(30)
			T.expect(table.find(ds.data["1"].items, "weapon.m9bayonet") ~= nil)
			T.expect(table.find(ds.data["1"].items, "skin.awp.balise") ~= nil)
		end)

		T.it("une opération en erreur est un refus immédiat, pas une panne du DataStore", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 100)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local state = server.transact(alice, function(_record)
				error("bug simulé")
			end)
			T.expect(state.done, "sans attente de nouvel essai")
			T.expectEqual(state.status, "rejected")
			T.expectEqual(state.result, "error")
			T.expectEqual(ds.writes, 0)
			T.expect(hasWarning(server, "bug simulé"))
			T.expect(not hasWarning(server, "sauvegarde impossible"))
		end)

		T.it("spend : un refus autre que le solde (portefeuille invalide) rend `failed`", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 100)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local state = server.transact(alice, function(record)
				record.wallet.dollars = -1
				return record, nil
			end)
			T.expectEqual(state.status, "rejected")
			T.expectEqual(state.result, "invalid")
			T.expectEqual(storedBalance(ds, 1), 100)
		end)

		T.it("Studio sans accès aux API : une transaction s'applique au solde de session, sans écriture", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			ds.failures = 3
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			sched.advance(10)
			alice.attributes.DebugDollars = 300
			server.Wallet.applyDebug(alice)
			local state = server.transact(alice, function(record)
				local w = Wallet.debit(record.wallet, 120, "dollars")
				if not w then
					return nil, "insufficient"
				end
				record.wallet = w
				table.insert(record.items, "skin.awp.balise")
				return record, "achat"
			end)
			T.expectEqual(state.status, "ok")
			T.expectEqual(state.result, "achat")
			T.expectEqual(server.Wallet.balance(alice), START + 180)
			T.expect(server.Inventory.owned(alice)["skin.awp.balise"])
			T.expectEqual(server.spend(alice, START + 181).status, "insufficient")
			T.expectEqual(ds.writes, 0)
		end)
		T.it("une erreur après l'écriture rend quand même le tour : les écritures suivantes passent", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 500)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local setAttribute = alice.SetAttribute
			local thrown = false
			-- Cette méthode permet de faire échouer une seule publication de l'inventaire lorsqu'un test simule un bug.
			function alice.SetAttribute(self, name: string, value: any)
				if name == "OwnedItems" and not thrown then
					thrown = true
					error("publication en panne (simulé)")
				end
				setAttribute(self, name, value)
			end
			local state = server.transact(alice, function(record)
				table.insert(record.items, "skin.awp.balise")
				return record, nil
			end)
			T.expect(state.done)
			T.expect(thrown)
			T.expect(hasWarning(server, "écriture en erreur"))
			local spend = server.spend(alice, 100)
			sched.advance(10)
			T.expect(spend.done, "pas de blocage")
			T.expectEqual(spend.status, "ok")
			T.expectEqual(storedBalance(ds, 1), 400)
		end)

		T.it("DebugDollars sur un enregistrement d'un format refusé : pas de solde de session", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			ds.data["1"] = { schemaVersion = 99, items = {} }
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			alice.attributes.DebugDollars = 500
			server.Wallet.applyDebug(alice)
			T.expectEqual(server.Wallet.balance(alice), nil)
			T.expectEqual(alice.attributes.Dollars, nil)
		end)
		T.it("format refusé en cours de session : solde retiré de l'affichage, gains perdus signalés", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 100)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			T.expectEqual(alice.attributes.Dollars, 100)
			-- Un serveur plus récent réécrit l'enregistrement dans un schéma inconnu
			ds.data["1"] = { schemaVersion = 99, items = {} }
			server.Wallet.add(alice, 25)
			sched.advance(10)
			T.expectEqual(alice.attributes.Dollars, nil)
			T.expectEqual(server.Wallet.balance(alice), nil)
			T.expect(hasWarning(server, "dollars perdus : 25"))
			T.expectEqual(ds.data["1"].schemaVersion, 99, "enregistrement intact")
		end)
	end)

	T.describe("WalletStore : DebugDollars (Studio)", function()
		T.it("ajoute puis retire, sans descendre sous 0", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			alice.attributes.DebugDollars = 1500
			server.Wallet.applyDebug(alice)
			T.expectEqual(server.Wallet.balance(alice), START + 1500)
			T.expectEqual(alice.attributes.DebugDollars, nil, "attribut remis à nil")
			sched.advance(10)
			T.expectEqual(storedBalance(ds, 1), START + 1500)
			alice.attributes.DebugDollars = -(START + 2000)
			sched.task.spawn(server.Wallet.applyDebug, alice)
			T.expectEqual(server.Wallet.balance(alice), 0)
			T.expectEqual(storedBalance(ds, 1), 0)
		end)

		T.it("sans accès aux API : solde de session, jamais écrit", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			ds.failures = 3
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			sched.advance(10)
			alice.attributes.DebugDollars = 500
			server.Wallet.applyDebug(alice)
			T.expectEqual(server.Wallet.balance(alice), START + 500)
			T.expectEqual(alice.attributes.Dollars, START + 500)
			alice.attributes.DebugDollars = -200
			server.Wallet.applyDebug(alice)
			T.expectEqual(server.Wallet.balance(alice), START + 300)
			server.leave(alice)
			sched.advance(600)
			T.expectEqual(ds.writes, 0)
		end)
	end)

	-- Tirages de la caisse premium de la saison 1 (#730, chances 72 / 20 / 6 / 2) : le roll 72,5 tire MUE (RARE), un roll
	-- de 10 TARTAN (COMMUN)
	local PREMIUM = "crate.season1.premium"
	local BASIC = "crate.season1.basic"
	local ROLL_IMPACT = 72.5

	-- Cette méthode permet de savoir si un skin est dans les items stockés d'un joueur lorsqu'un test vérifie un achat.
	local function storedHas(ds, userId: number, id: string): boolean
		local record = ds.data[tostring(userId)]
		return record ~= nil and table.find(record.items, id) ~= nil
	end

	T.describe("Achat de caisse (#393, CrateService.buy)", function()
		-- Caisses en vente : premium, 100 gemmes (#736) ; doublon RARE (MUE) remboursé 40 % d'une caisse basique en dollars
		local REFUND_RARE = 8000

		T.it(
			"achat premium : gemmes débitées et skin donné en une écriture, réponse après l'écriture",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				seed(ds, 1, 400, 200)
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				ds.latency = 1
				local buy = server.buy(alice, PREMIUM, ROLL_IMPACT)
				T.expect(not buy.done, "attend l'écriture")
				sched.advance(1)
				T.expect(buy.done)
				T.expectEqual(buy.reply.ok, true)
				T.expectEqual(buy.reply.skinId, "skin.awp.mue")
				T.expectEqual(buy.reply.rarity, "rare")
				T.expectEqual(buy.reply.added, true)
				T.expectEqual(buy.reply.refund, 0)
				T.expectEqual(ds.writes, 1, "une seule écriture")
				T.expectEqual(storedWallet(ds, 1).gems, 100, "100 gemmes débitées")
				T.expectEqual(storedWallet(ds, 1).dollars, 400, "dollars intacts")
				T.expect(storedHas(ds, 1, "skin.awp.mue"), "skin écrit avec le débit")
				T.expectEqual(server.Inventory.owned(alice)["skin.awp.mue"], true, "possédé tout de suite")
				T.expectEqual(alice.attributes.Gems, 100)
			end
		)

		T.it("doublon d'une caisse premium : remboursé en dollars, aucune gemme rendue, aucun item ajouté", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 600, { "skin.awp.mue" })
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local buy = server.buy(alice, PREMIUM, ROLL_IMPACT)
			T.expectEqual(buy.reply.ok, true)
			T.expectEqual(buy.reply.added, false)
			T.expectEqual(buy.reply.refund, REFUND_RARE)
			T.expectEqual(storedWallet(ds, 1).gems, 500)
			T.expectEqual(storedWallet(ds, 1).dollars, REFUND_RARE)
			T.expectEqual(#ds.data["1"].items, 1)
			T.expectEqual(alice.attributes.Dollars, REFUND_RARE)
			T.expectEqual(alice.attributes.Gems, 500)
		end)

		T.it("gemmes insuffisantes : refus, même riche en dollars, rien d'écrit, rien donné", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 1000000, 99)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local buy = server.buy(alice, PREMIUM, ROLL_IMPACT)
			T.expectEqual(buy.reply.ok, false)
			T.expectEqual(buy.reply.reason, "insufficient")
			T.expectEqual(ds.writes, 0)
			T.expectEqual(storedBalance(ds, 1, "gems"), 99)
			T.expectEqual(server.Inventory.owned(alice)["skin.awp.mue"], nil)
		end)

		T.it("solde local suffisant mais dépensé sur un autre serveur : refus sur le stocké", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 600)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			seed(ds, 1, 0, 50)
			local buy = server.buy(alice, PREMIUM, ROLL_IMPACT)
			T.expectEqual(buy.reply.reason, "insufficient")
			T.expectEqual(alice.attributes.Gems, 50, "copie locale recalée")
		end)

		T.it("deux serveurs achètent en même temps avec 150 gemmes : un seul passe, solde jamais négatif", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 150)
			local serverA = makeServer(sched, ds)
			local serverB = makeServer(sched, ds)
			local onA = serverA.join(1)
			local onB = serverB.join(1)
			ds.latency = 1
			local buyA = serverA.buy(onA, PREMIUM, 10)
			local buyB = serverB.buy(onB, PREMIUM, 10)
			sched.advance(5)
			T.expect(buyA.done and buyB.done)
			local passed = (if buyA.reply.ok then 1 else 0) + (if buyB.reply.ok then 1 else 0)
			T.expectEqual(passed, 1)
			local refused = if buyA.reply.ok then buyB.reply else buyA.reply
			T.expectEqual(refused.reason, "insufficient")
			T.expectEqual(storedBalance(ds, 1, "gems"), 50)
			T.expectEqual(#ds.data["1"].items, 1, "un seul skin")
		end)

		T.it("écriture en échec : `failed`, rien débité, rien donné", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 600)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.failures = 4 -- trois essais d'écriture, puis la lecture de vérification
			local buy = server.buy(alice, PREMIUM, ROLL_IMPACT)
			sched.advance(10)
			T.expect(buy.done)
			T.expectEqual(buy.reply.ok, false)
			T.expectEqual(buy.reply.reason, "failed")
			T.expectEqual(buy.reply.skinId, nil, "rien de révélé")
			T.expectEqual(storedBalance(ds, 1, "gems"), 600)
			T.expect(not storedHas(ds, 1, "skin.awp.mue"))
			T.expectEqual(server.Inventory.owned(alice)["skin.awp.mue"], nil)
			T.expectEqual(alice.attributes.Gems, 600)
		end)

		T.it("écrit mais réponse perdue (rejeu) : débité une fois, réponse juste, skin neuf", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 600)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.commitThenFail = 1
			local buy = server.buy(alice, PREMIUM, ROLL_IMPACT)
			sched.advance(10)
			T.expect(buy.done)
			T.expectEqual(buy.reply.ok, true)
			-- Verdict inconnu sur un rejeu (#400) : jamais « obtenu » affirmé
			T.expectEqual(buy.reply.replayed, true)
			T.expectEqual(buy.reply.added, nil)
			-- Le nouvel essai trouve la marque de l'achat : il réécrit la fusion sans réappliquer l'opération
			T.expectEqual(storedBalance(ds, 1, "gems"), 500, "débité une seule fois")
			T.expectEqual(#ds.data["1"].items, 1)
			T.expectEqual(server.Inventory.owned(alice)["skin.awp.mue"], true)
		end)

		T.it("rejeu d'un doublon : remboursé une fois, réponse « doublon »", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 600, { "skin.awp.mue" })
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.commitThenFail = 1
			local buy = server.buy(alice, PREMIUM, ROLL_IMPACT)
			sched.advance(10)
			T.expectEqual(buy.reply.ok, true)
			T.expectEqual(buy.reply.added, false)
			T.expectEqual(buy.reply.refund, REFUND_RARE)
			T.expectEqual(storedBalance(ds, 1, "gems"), 500)
			T.expectEqual(storedBalance(ds, 1), REFUND_RARE)
		end)

		T.it("double clic : le second achat est refusé `busy` sans rien faire", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 2000)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.latency = 1
			local first = server.buy(alice, PREMIUM, ROLL_IMPACT)
			local second = server.buy(alice, PREMIUM, ROLL_IMPACT)
			T.expect(second.done, "refusé tout de suite")
			T.expectEqual(second.reply.reason, "busy")
			sched.advance(2)
			T.expectEqual(first.reply.ok, true)
			T.expectEqual(storedBalance(ds, 1, "gems"), 1900, "un seul débit")
			-- Le tour est rendu : un achat suivant passe
			local third = server.buy(alice, PREMIUM, 10)
			sched.advance(2)
			T.expectEqual(third.reply.ok, true)
			T.expectEqual(storedBalance(ds, 1, "gems"), 1800)
		end)

		T.it("tout le contenu déjà possédé : refus `owned` avant tout tirage, rien d'écrit", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			-- Tous les skins de la saison sauf les légendaires : la basique (sans légendaire, #730) est complète
			local skins = {}
			for _, row in server.Catalog.contents(server.Catalog.crate(PREMIUM), server.Rules.ITEMS) do
				if row.rarity.id ~= "legendary" then
					table.insert(skins, row.skin)
				end
			end
			seed(ds, 1, 30000, 600, skins)
			local alice = server.join(1)
			local buy = server.buy(alice, BASIC, ROLL_IMPACT)
			T.expectEqual(buy.reply.reason, "owned")
			T.expectEqual(ds.writes, 0)
			T.expectEqual(storedBalance(ds, 1), 30000)
			T.expectEqual(server.buy(alice, PREMIUM, 99.5).reply.ok, true, "la premium donne encore un légendaire")
		end)

		T.it("inventaire pas chargé, caisse inconnue : refus sans écriture", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 600)
			ds.latency = 5
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local early = server.buy(alice, PREMIUM, ROLL_IMPACT)
			T.expectEqual(early.reply.reason, "loading")
			sched.advance(5)
			local unknown = server.buy(alice, "crate.inconnue", ROLL_IMPACT)
			T.expectEqual(unknown.reply.reason, "unknown")
			T.expectEqual(ds.writes, 0)
		end)

		T.it("format stocké refusé (schéma plus récent) : refus `loading`", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			ds.data["1"] = { schemaVersion = 99, items = {}, wallet = { dollars = 0, gems = 600 } }
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local buy = server.buy(alice, PREMIUM, ROLL_IMPACT)
			T.expectEqual(buy.reply.reason, "loading")
			T.expectEqual(ds.data["1"].schemaVersion, 99, "rien de réécrit")
		end)

		T.it(
			"caisse basique payée en dollars : ouverte même à un joueur restreint, premium refusée (#736)",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				seed(ds, 1, 25000, 500)
				local server = makeServer(sched, ds)
				server.policy.restricted[1] = true
				local alice = server.join(1)
				local premium = server.buy(alice, PREMIUM, ROLL_IMPACT)
				sched.advance(1)
				T.expectEqual(premium.reply.reason, "region", "premium : objet aléatoire payant")
				T.expectEqual(ds.writes, 0, "refus avant tout tirage, rien d'écrit")
				local buy = server.buy(alice, BASIC, ROLL_IMPACT)
				sched.advance(1)
				T.expectEqual(buy.reply.ok, true, "basique : pas un objet aléatoire payant")
				T.expectEqual(
					buy.reply.skinId,
					"skin.m9bayonet.piedpoule",
					"basique : 72,5 tombe dans les communs (80 %)"
				)
				T.expectEqual(buy.reply.rarity, "common")
				T.expectEqual(storedWallet(ds, 1).dollars, 5000)
				T.expectEqual(storedWallet(ds, 1).gems, 500, "gemmes intactes")
			end
		)

		T.it("ouverture de test (Studio) : gratuite, ni débit ni remboursement, distincte de l'achat", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 600, { "skin.awp.mue" })
			local server = makeServer(sched, ds, { studio = true })
			local alice = server.join(1)
			local opened = server.open(alice, PREMIUM, ROLL_IMPACT)
			T.expectEqual(opened.ok, true)
			T.expectEqual(opened.added, false, "doublon : rien de plus")
			T.expectEqual(opened.refund, nil, "pas de remboursement")
			sched.advance(600)
			T.expectEqual(storedBalance(ds, 1, "gems"), 600, "pas de débit")
			T.expectEqual(storedBalance(ds, 1), 0, "pas de remboursement")
		end)

		T.it("ouverture de test refusée hors Studio pour un joueur ordinaire", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			T.expectEqual(server.open(alice, PREMIUM, ROLL_IMPACT).reason, "forbidden")
		end)

		T.it("Studio sans accès aux API : achat appliqué au portefeuille de session, jamais écrit", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			ds.failures = 3 -- lecture du chargement en échec (trois essais)
			local server = makeServer(sched, ds, { studio = true })
			local alice = server.join(1)
			sched.advance(10)
			alice.attributes.DebugGems = 700
			server.Wallet.applyDebug(alice)
			T.expectEqual(alice.attributes.Gems, 700)
			local buy = server.buy(alice, PREMIUM, ROLL_IMPACT)
			T.expectEqual(buy.reply.ok, true)
			T.expectEqual(alice.attributes.Gems, 600)
			T.expectEqual(server.Inventory.owned(alice)["skin.awp.mue"], true)
			T.expectEqual(ds.writes, 0, "jamais écrit")
		end)
	end)

	T.describe("Achat de tenue (#543, OutfitService.buy)", function()
		-- Tenue en vente sur main (prix lu au catalogue, comme le fait le serveur) : en gemmes depuis #736
		local OUTFIT = "outfit.mercure"
		local PRICE = 500

		T.it("achat : solde exact débité et tenue donnée en une écriture, réponse après l'écriture", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 2000, 1000)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.latency = 1
			local buy = server.buyOutfit(alice, OUTFIT)
			T.expect(not buy.done, "attend l'écriture")
			sched.advance(1)
			T.expect(buy.done)
			T.expectEqual(buy.reply.ok, true)
			T.expectEqual(buy.reply.outfitId, OUTFIT)
			T.expectEqual(buy.reply.rarity, "exceptional")
			T.expectEqual(buy.reply.price, PRICE)
			T.expectEqual(ds.writes, 1, "une seule écriture")
			T.expectEqual(storedWallet(ds, 1).gems, 1000 - PRICE, "gemmes débitées")
			T.expectEqual(storedWallet(ds, 1).dollars, 2000, "dollars intacts")
			T.expect(storedHas(ds, 1, OUTFIT), "tenue écrite avec le débit")
			T.expectEqual(server.Inventory.owned(alice)[OUTFIT], true, "possédée tout de suite (onglet TENUE)")
			T.expectEqual(alice.attributes.Gems, 1000 - PRICE)
		end)

		T.it("double clic : le second achat est refusé `busy`, un seul débit", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 9000)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.latency = 1
			local first = server.buyOutfit(alice, OUTFIT)
			local second = server.buyOutfit(alice, OUTFIT)
			T.expect(second.done, "refusé tout de suite")
			T.expectEqual(second.reply.reason, "busy")
			sched.advance(2)
			T.expectEqual(first.reply.ok, true)
			T.expectEqual(storedBalance(ds, 1, "gems"), 9000 - PRICE, "un seul débit")
			-- Le tour est rendu : un nouvel achat de la même tenue est refusé `owned`, sans écriture
			local writes = ds.writes
			local third = server.buyOutfit(alice, OUTFIT)
			sched.advance(2)
			T.expectEqual(third.reply.reason, "owned")
			T.expectEqual(ds.writes, writes, "rien d'écrit")
			T.expectEqual(storedBalance(ds, 1, "gems"), 9000 - PRICE)
		end)

		T.it("écrit mais réponse perdue (rejeu) : débité une fois, possédée, verdict neutre", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 3000)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.commitThenFail = 1
			local buy = server.buyOutfit(alice, OUTFIT)
			sched.advance(10)
			T.expect(buy.done)
			T.expectEqual(buy.reply.ok, true)
			T.expectEqual(buy.reply.outfitId, OUTFIT)
			T.expectEqual(buy.reply.replayed, true)
			T.expectEqual(buy.reply.price, nil, "aucune dépense incertaine comptée")
			T.expectEqual(storedBalance(ds, 1, "gems"), 3000 - PRICE, "débité une seule fois")
			T.expectEqual(#ds.data["1"].items, 1)
			T.expectEqual(server.Inventory.owned(alice)[OUTFIT], true)
		end)

		T.it("déjà possédée (session) : refus `owned` avant toute écriture", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 9000, { OUTFIT })
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local buy = server.buyOutfit(alice, OUTFIT)
			T.expectEqual(buy.reply.ok, false)
			T.expectEqual(buy.reply.reason, "owned")
			T.expectEqual(ds.writes, 0)
			T.expectEqual(storedBalance(ds, 1, "gems"), 9000)
		end)

		T.it(
			"achetée entre-temps sur un autre serveur : `owned`, rien de débité, possédée dans la session",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				seed(ds, 1, 0, 9000)
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				seed(ds, 1, 0, 6500, { OUTFIT })
				T.expectEqual(server.Inventory.owned(alice)[OUTFIT], nil, "la session ne le sait pas encore")
				local buy = server.buyOutfit(alice, OUTFIT)
				T.expectEqual(buy.reply.ok, false)
				T.expectEqual(buy.reply.reason, "owned")
				T.expectEqual(storedBalance(ds, 1, "gems"), 6500, "pas de second débit")
				T.expectEqual(#ds.data["1"].items, 1)
				-- Sans quoi l'onglet TENUE refuserait de l'équiper (`not_owned`, journalisé) jusqu'à la session suivante
				T.expectEqual(server.Inventory.owned(alice)[OUTFIT], true, "items stockés relus par l'écriture")
				T.expectEqual(alice.attributes.Gems, 6500, "solde publié recalé")
			end
		)

		T.it("deux serveurs achètent la même tenue en même temps : un seul débit", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 9000)
			local serverA = makeServer(sched, ds)
			local serverB = makeServer(sched, ds)
			local onA = serverA.join(1)
			local onB = serverB.join(1)
			ds.latency = 1
			local buyA = serverA.buyOutfit(onA, OUTFIT)
			local buyB = serverB.buyOutfit(onB, OUTFIT)
			sched.advance(5)
			T.expect(buyA.done and buyB.done)
			local passed = (if buyA.reply.ok then 1 else 0) + (if buyB.reply.ok then 1 else 0)
			T.expectEqual(passed, 1)
			local refused = if buyA.reply.ok then buyB.reply else buyA.reply
			T.expectEqual(refused.reason, "owned")
			T.expectEqual(storedBalance(ds, 1, "gems"), 9000 - PRICE)
			T.expectEqual(#ds.data["1"].items, 1, "une seule tenue")
		end)

		T.it("solde stocké insuffisant : refus, rien d'écrit, rien donné", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, PRICE - 1)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local buy = server.buyOutfit(alice, OUTFIT)
			T.expectEqual(buy.reply.reason, "insufficient")
			T.expectEqual(ds.writes, 0)
			T.expectEqual(storedBalance(ds, 1, "gems"), PRICE - 1)
			T.expectEqual(server.Inventory.owned(alice)[OUTFIT], nil)
		end)

		T.it("écriture en échec : `failed`, rien débité, rien donné", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 3000)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.failures = 4 -- trois essais d'écriture, puis la lecture de vérification
			local buy = server.buyOutfit(alice, OUTFIT)
			sched.advance(10)
			T.expect(buy.done)
			T.expectEqual(buy.reply.reason, "failed")
			T.expectEqual(buy.reply.outfitId, nil, "rien de révélé")
			T.expectEqual(storedBalance(ds, 1, "gems"), 3000)
			T.expect(not storedHas(ds, 1, OUTFIT))
			T.expectEqual(server.Inventory.owned(alice)[OUTFIT], nil)
		end)

		T.it("inventaire pas chargé, tenue inconnue ou pas une tenue : refus sans écriture", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 9000)
			ds.latency = 5
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			T.expectEqual(server.buyOutfit(alice, OUTFIT).reply.reason, "loading")
			sched.advance(5)
			T.expectEqual(server.buyOutfit(alice, "outfit.inconnue").reply.reason, "unknown")
			T.expectEqual(server.buyOutfit(alice, "weapon.m9bayonet").reply.reason, "unknown")
			T.expectEqual(ds.writes, 0)
		end)
	end)

	T.describe("Missions du jour (#731, MissionService)", function()
		local Mission = Loader.new({}):require("src/shared/MissionRules")
		local DAY = 20809

		-- Cette méthode permet de lire les missions stockées d'un joueur dans le faux DataStore lorsqu'un test les vérifie.
		local function storedMissions(ds, userId: number)
			local record = ds.data[tostring(userId)]
			return record and record.missions
		end

		-- Cette méthode permet de lancer une récupération (bloquante) dans sa propre coroutine lorsqu'un test la demande ;
		-- renvoie un état rempli à la fin (`done`, `reply`).
		local function claim(server, sched, player, id: string)
			local state = { done = false, reply = nil }
			sched.task.spawn(function()
				state.reply = server.Missions.claim(player, id)
				state.done = true
			end)
			return state
		end

		-- Cette méthode permet de faire tuer un bot à un joueur lorsqu'un test fait avancer ses missions ; `hit` : dernier coup.
		local function kill(server, sched, player, hit: any?, streak: number?)
			local last = hit or {}
			server.Missions.onKill({ id = -1, isBot = true }, { id = player.UserId, isBot = false, player = player }, {
				weapon = last.weapon or "AWP",
				headshot = last.headshot == true,
				at = last.at or sched.now,
			}, streak or 1)
		end

		-- Cette méthode permet de placer l'horloge simulée à midi du premier jour où une mission est tirée.
		local function onDayOf(sched, id: string): number
			for day = DAY, DAY + 8 do
				if Mission.find(day, id) then
					sched.epoch = day * 86400 + 12 * 3600 - sched.now
					return day
				end
			end
			error(id .. " jamais tirée")
		end

		-- Cette méthode permet de lire l'avancée publiée d'une mission (attribut du Player) lorsqu'un test la vérifie.
		local function shown(sched, player, id: string)
			local view = Mission.view(player.attributes.Missions, sched.os.time())
			for _, entry in view.entries do
				if entry.mission.id == id then
					return entry
				end
			end
			return nil
		end

		T.it("se connecter : 10 000 $ écrits tout de suite, refusée une seconde fois", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			T.expectEqual(shown(sched, alice, "login").state, "ready")
			local first = claim(server, sched, alice, "login")
			T.expectEqual(first.reply.ok, true)
			T.expectEqual(first.reply.dollars, 10000)
			T.expectEqual(storedBalance(ds, 1), 10000)
			T.expectEqual(storedBalance(ds, 1, "gems"), 0)
			T.expectEqual(storedWallet(ds, 1).rewardDay, DAY)
			T.expectEqual(ds.data["1"].schemaVersion, 7)
			T.expectEqual(alice.attributes.Dollars, 10000)
			T.expectEqual(shown(sched, alice, "login").state, "claimed")
			local second = claim(server, sched, alice, "login")
			T.expectEqual(second.reply.ok, false)
			T.expectEqual(second.reply.reason, "claimed")
			T.expectEqual(storedBalance(ds, 1), 10000)
		end)

		T.it("jour de la publication : récompense du jour prise en schéma 5, pas de cumul", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 10000)
			ds.data["1"].schemaVersion = 5
			ds.data["1"].wallet.rewardDay = DAY
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			T.expectEqual(shown(sched, alice, "login").state, "claimed")
			T.expectEqual(claim(server, sched, alice, "login").reply.reason, "claimed")
			T.expectEqual(storedBalance(ds, 1), 10000)
			T.expectEqual(ds.writes, 0)
		end)

		T.it("kills de bots : avancée publiée tout de suite, écrite une fois, début et fin signalés", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			onDayOf(sched, "kills")
			local alice = server.join(1)
			for i = 1, 9 do
				kill(server, sched, alice, nil, 0)
				T.expectEqual(shown(sched, alice, "kills").count, i)
			end
			T.expectEqual(ds.writes, 0, "rien d'écrit à chaque kill")
			sched.advance(10)
			T.expectEqual(ds.writes, 1)
			T.expectEqual(storedMissions(ds, 1).counts.kills, 9)
			T.expectEqual(claim(server, sched, alice, "kills").reply.reason, "unfinished")
			kill(server, sched, alice, nil, 0)
			kill(server, sched, alice, nil, 0)
			T.expectEqual(shown(sched, alice, "kills").state, "ready")
			T.expectEqual(table.concat(server.missionEvents, ", "), "début kills, fin kills")
			-- Récupérée avant l'écriture des derniers kills : le lot part dans la même transaction
			local got = claim(server, sched, alice, "kills")
			T.expectEqual(got.reply.ok, true, tostring(got.reply.reason))
			T.expectEqual(got.reply.dollars, 5000)
			T.expectEqual(got.reply.xp, 100)
			T.expectEqual(storedBalance(ds, 1), 5000)
			T.expectEqual(ds.data["1"].progress.xp, 100)
			T.expectEqual(alice.attributes.AccountXp, 100)
			T.expectEqual(claim(server, sched, alice, "kills").reply.reason, "claimed")
			sched.advance(600)
			T.expectEqual(storedBalance(ds, 1), 5000)
		end)

		T.it("missions d'adresse : en l'air, vitesse, tête à l'AWP, série", function()
			local cases = {
				{ id = "airKills", need = 3, set = { airborne = true, speed = 0 } },
				{ id = "fastKill", need = 1, set = { airborne = false, speed = 160 } },
				{ id = "awpHeadshots", need = 2, set = { airborne = false, speed = 0 }, hit = { headshot = true } },
			}
			for _, case in cases do
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				local server = makeServer(sched, ds)
				onDayOf(sched, case.id)
				local alice = server.join(1)
				kill(server, sched, alice)
				T.expectEqual(shown(sched, alice, case.id).count, 0, case.id .. " : kill ordinaire")
				server.kill = case.set
				for _ = 1, case.need do
					kill(server, sched, alice, case.hit)
				end
				T.expectEqual(shown(sched, alice, case.id).state, "ready", case.id)
			end
			local sched = makeScheduler()
			local server = makeServer(sched, makeDataStore(sched))
			onDayOf(sched, "streak")
			local alice = server.join(1)
			for _, streak in { 1, 2, 1, 2 } do
				kill(server, sched, alice, nil, streak)
			end
			T.expectEqual(shown(sched, alice, "streak").count, 2, "mort entre les deux séries")
			kill(server, sched, alice, nil, 3)
			T.expectEqual(shown(sched, alice, "streak").state, "ready")
		end)

		T.it("victime tombée longtemps après le coup : ni « en l'air » ni vitesse", function()
			local sched = makeScheduler()
			local server = makeServer(sched, makeDataStore(sched))
			onDayOf(sched, "airKills")
			local alice = server.join(1)
			server.kill = { airborne = true, speed = 400 }
			sched.advance(10)
			kill(server, sched, alice, { at = sched.now - 2 })
			T.expectEqual(shown(sched, alice, "airKills").count, 0)
			kill(server, sched, alice)
			T.expectEqual(shown(sched, alice, "airKills").count, 1)
		end)

		T.it("fin de manche : jouée et top 3 ; AFK, rien", function()
			local sched = makeScheduler()
			local server = makeServer(sched, makeDataStore(sched))
			onDayOf(sched, "rounds")
			local alice = server.join(1)
			server.Missions.onRoundEnd({ { player = alice, played = false, rank = 1 } })
			T.expectEqual(shown(sched, alice, "rounds").count, 0, "AFK")
			server.Missions.onRoundEnd({ { player = alice, played = true, rank = 6 } })
			server.Missions.onRoundEnd({ { player = alice, played = true, rank = 6 } })
			T.expectEqual(shown(sched, alice, "rounds").state, "ready")
			local other = makeScheduler()
			local podium = makeServer(other, makeDataStore(other))
			onDayOf(other, "topThree")
			local bob = podium.join(2)
			podium.Missions.onRoundEnd({ { player = bob, played = false, rank = 1 } })
			podium.Missions.onRoundEnd({ { player = bob, played = true, rank = 4 } })
			T.expectEqual(shown(other, bob, "topThree").count, 0)
			podium.Missions.onRoundEnd({ { player = bob, played = true, rank = 3 } })
			T.expectEqual(shown(other, bob, "topThree").state, "ready")
		end)

		T.it("entraînement : aucune avancée, aucune récompense", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds, { training = true })
			onDayOf(sched, "kills")
			local alice = server.join(1)
			kill(server, sched, alice)
			T.expectEqual(shown(sched, alice, "kills").count, 0)
			T.expectEqual(claim(server, sched, alice, "login").reply.reason, "disabled")
			sched.advance(600)
			T.expectEqual(ds.writes, 0)
		end)

		T.it("joueur parti juste après un kill : avancée écrite, reprise sur un autre serveur", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local first = makeServer(sched, ds)
			onDayOf(sched, "kills")
			local alice = first.join(1)
			for _ = 1, 4 do
				kill(first, sched, alice)
			end
			first.leave(alice)
			sched.advance(1)
			local second = makeServer(sched, ds)
			local again = second.join(1)
			T.expectEqual(shown(sched, again, "kills").count, 4)
			for _ = 1, 6 do
				kill(second, sched, again)
			end
			T.expectEqual(claim(second, sched, again, "kills").reply.ok, true)
		end)

		T.it("arrêt du serveur : avancée en attente écrite", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			onDayOf(sched, "kills")
			local alice = server.join(1)
			kill(server, sched, alice)
			server.close()
			sched.advance(30)
			T.expectEqual(storedMissions(ds, 1).counts.kills, 1)
		end)

		T.it("deux serveurs : une seule récompense, la même mission récupérée des deux côtés", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local a, b = makeServer(sched, ds), makeServer(sched, ds)
			local onA, onB = a.join(1), b.join(1)
			T.expectEqual(claim(a, sched, onA, "login").reply.ok, true)
			T.expectEqual(claim(b, sched, onB, "login").reply.reason, "claimed")
			T.expectEqual(storedBalance(ds, 1), 10000)
			T.expectEqual(shown(sched, onB, "login").state, "claimed", "l'autre serveur relit le stocké")
		end)

		T.it("double clic pendant l'écriture : refusé busy, payé une fois", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.latency = 2
			local first = claim(server, sched, alice, "login")
			T.expectEqual(claim(server, sched, alice, "login").reply.reason, "busy")
			sched.advance(5)
			T.expectEqual(first.reply.ok, true)
			T.expectEqual(storedBalance(ds, 1), 10000)
		end)

		T.it("réponse perdue (écrite, signalée en échec) : payé une seule fois, avancée pas doublée", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			onDayOf(sched, "kills")
			local alice = server.join(1)
			for _ = 1, 3 do
				kill(server, sched, alice)
			end
			ds.commitThenFail = 1
			local state = claim(server, sched, alice, "login")
			sched.advance(30)
			T.expectEqual(state.reply.ok, true)
			T.expectEqual(storedBalance(ds, 1), 10000)
			T.expectEqual(storedMissions(ds, 1).counts.kills, 3)
			sched.advance(600)
			T.expectEqual(storedBalance(ds, 1), 10000)
			T.expectEqual(storedMissions(ds, 1).counts.kills, 3)
		end)

		T.it("les trois récupérées : une caisse basique en attente, ouvrable au shop", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			for _, mission in Mission.ofDay(DAY) do
				alice.attributes.DebugMission = mission.id .. ":" .. mission.target
				if mission.kind ~= "login" then
					server.Missions.applyDebug(alice)
				end
			end
			T.expectEqual(server.missionEvents[#server.missionEvents]:match("%(toutes%)"), "(toutes)")
			for i, mission in Mission.ofDay(DAY) do
				local got = claim(server, sched, alice, mission.id)
				T.expectEqual(got.reply.ok, true, mission.id)
				T.expectEqual(got.reply.crates, if i == 3 then 1 else 0)
			end
			T.expectEqual(storedBalance(ds, 1), 20000)
			T.expectEqual(ds.data["1"].progress.xp, 200)
			T.expectEqual(ds.data["1"].progress.crates.basic, 1)
			T.expectEqual(alice.attributes.TierCratesBasic, 1)
			server.rolls.value = 0
			local opened
			sched.task.spawn(function()
				opened = server.Levels.openTierCrate(alice, "crate.season1.basic")
			end)
			T.expectEqual(opened.ok, true)
			T.expectEqual(alice.attributes.TierCratesBasic, 0)
		end)

		T.it("finie la veille sans être récupérée : versée à la connexion suivante, une seule fois", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local day = onDayOf(sched, "kills")
			local alice = server.join(1)
			for _ = 1, 10 do
				kill(server, sched, alice, nil, 0)
			end
			server.leave(alice)
			sched.advance(1)
			sched.epoch += 86400
			local again = server.join(1)
			-- 5 000 $ de la mission et 10 000 $ de « Se connecter » de ce jour-là
			T.expectEqual(storedBalance(ds, 1), 15000)
			T.expectEqual(ds.data["1"].progress.xp, 100)
			T.expectEqual(storedMissions(ds, 1).day, day + 1)
			T.expectEqual(shown(sched, again, "login").state, "ready", "celle d'aujourd'hui reste à prendre")
			server.leave(again)
			sched.advance(1)
			server.join(1)
			T.expectEqual(storedBalance(ds, 1), 15000)
		end)

		T.it("versée d'office puis connexions sans jouer ni cliquer : rien de plus les jours suivants", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			onDayOf(sched, "kills")
			local alice = server.join(1)
			for _ = 1, 10 do
				kill(server, sched, alice, nil, 0)
			end
			server.leave(alice)
			for _ = 1, 3 do
				sched.advance(1)
				sched.epoch += 86400
				server.leave(server.join(1))
				T.expectEqual(storedBalance(ds, 1), 15000)
			end
		end)

		T.it("clic pendant le versement d'office de la veille : attend son tour, payé", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			onDayOf(sched, "kills")
			local alice = server.join(1)
			for _ = 1, 10 do
				kill(server, sched, alice, nil, 0)
			end
			sched.advance(60)
			sched.epoch += 86400
			ds.latency = 2
			sched.task.spawn(server.Missions.settle, alice)
			local state = claim(server, sched, alice, "login")
			T.expectEqual(state.done, false, "en attente, pas refusé")
			sched.advance(60)
			T.expectEqual(state.reply.ok, true)
			T.expectEqual(storedBalance(ds, 1), 25000, "la veille une fois, puis aujourd'hui")
		end)

		T.it("minuit en pleine session : avancées des deux jours gardées chacune à son jour", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local day = onDayOf(sched, "kills")
			local alice = server.join(1)
			for _ = 1, 10 do
				kill(server, sched, alice, nil, 0)
			end
			-- Avant toute écriture, le jour change et un autre kill arrive
			sched.epoch += 86400
			kill(server, sched, alice, nil, 0)
			server.Missions.onRoundEnd({ { player = alice, played = true, rank = 1 } })
			server.Missions.settle(alice)
			sched.advance(60)
			T.expectEqual(storedMissions(ds, 1).day, day + 1)
			T.expectEqual(storedMissions(ds, 1).counts.kills, nil)
			T.expectEqual(storedMissions(ds, 1).owed.dollars, 0)
			T.expectEqual(storedBalance(ds, 1), 15000, "la veille versée d'office")
		end)

		T.it("inventaire pas chargé ou pas sauvegardable : ni avancée, ni récompense", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			ds.failures = 3
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			sched.advance(10)
			kill(server, sched, alice)
			T.expectEqual(alice.attributes.Missions, nil)
			T.expectEqual(claim(server, sched, alice, "login").reply.reason, "loading")
			T.expectEqual(#server.missionEvents, 0)
			sched.advance(600)
			T.expectEqual(ds.writes, 0)
		end)

		T.it("gains en jouant en attente gardés à côté de la récompense", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			server.Wallet.add(alice, 30)
			T.expectEqual(claim(server, sched, alice, "login").reply.ok, true)
			sched.advance(600)
			T.expectEqual(storedBalance(ds, 1), 10030)
		end)

		T.it("DebugMission (Studio) : reset remet tout à zéro, se connecter comprise", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			claim(server, sched, alice, "login")
			alice.attributes.DebugMission = "reset"
			server.Missions.applyDebug(alice)
			T.expectEqual(alice.attributes.DebugMission, nil)
			T.expectEqual(storedWallet(ds, 1).rewardDay, 0)
			T.expectEqual(shown(sched, alice, "login").state, "ready")
			T.expectEqual(storedBalance(ds, 1), 10000, "solde intact")
		end)
	end)

	T.describe("WalletStore : gains en dollars sans plafond par jour (#736)", function()
		T.it("addDollars : montant crédité rendu, écrit en lot, aucun plafond par jour", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 100, 7)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			for _ = 1, 20 do
				T.expectEqual(server.Wallet.addDollars(alice, 40000), 40000, "chaque manche au plafond créditée")
			end
			T.expectEqual(alice.attributes.Dollars, 100 + 20 * 40000)
			T.expectEqual(server.Wallet.addDollars(alice, 0), 0, "montant nul : rien")
			sched.advance(10)
			local stored = storedWallet(ds, 1)
			T.expectEqual(stored.dollars, 100 + 20 * 40000)
			T.expectEqual(stored.gems, 7, "gemmes intactes")
			T.expectEqual(stored.dayEarned, nil, "plus de compteur du jour")
		end)

		T.it("pas chargé ou sauvegarde coupée : nil, rien de crédité", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			ds.failures = 3
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			sched.advance(10)
			T.expectEqual(server.Wallet.addDollars(alice, 5000), nil)
			T.expectEqual(alice.attributes.Dollars, nil)
			server.leave(alice)
			sched.advance(600)
			T.expectEqual(ds.writes, 0)
		end)

		T.it(
			"enregistrement de crédits (schéma 3) : achetés en gemmes, réécrit au schéma courant, reçus gardés",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				ds.data["1"] = {
					schemaVersion = 3,
					items = { "skin.awp.balise" },
					wallet = {
						earned = 400,
						purchased = 500,
						day = 20407,
						dayEarned = 60,
						rewardDay = 0,
						receipts = { "achat-ancien" },
					},
				}
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				T.expectEqual(alice.attributes.Dollars, 0)
				T.expectEqual(alice.attributes.Gems, 100, "500 crédits achetés = 100 gemmes")
				server.Wallet.addDollars(alice, 5000)
				sched.advance(10)
				local record = ds.data["1"]
				T.expectEqual(record.schemaVersion, 7)
				T.expectEqual(record.wallet.gems, 100, "les gemmes converties sont écrites, pas perdues")
				T.expectEqual(record.wallet.dollars, 5000)
				T.expectEqual(record.wallet.earned, nil, "anciens champs retirés")
				T.expectEqual(record.wallet.receipts[1], "achat-ancien")
				T.expectEqual(record.items[1], "skin.awp.balise")
			end
		)

		T.it("deux serveurs en même temps : leurs gains s'additionnent", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0)
			local one = makeServer(sched, ds)
			local two = makeServer(sched, ds)
			local onOne = one.join(1)
			local onTwo = two.join(1)
			T.expectEqual(one.Wallet.addDollars(onOne, 21000), 21000)
			T.expectEqual(two.Wallet.addDollars(onTwo, 9000), 9000)
			sched.advance(10)
			T.expectEqual(storedWallet(ds, 1).dollars, 30000)
		end)
	end)

	local Packs = Loader.new({}):require("src/shared/GemPacks")
	local PACK = Packs.PACKS[1] -- 100 gemmes (ancien pack de 500 crédits, #736)

	-- Cette méthode permet de savoir si un PurchaseId est inscrit dans le portefeuille stocké lorsqu'un test le vérifie.
	local function storedReceipt(ds, userId: number, purchaseId: string): boolean
		local w = storedWallet(ds, userId)
		return w ~= nil and table.find(w.receipts, purchaseId) ~= nil
	end

	T.describe("Reçus Robux (#395, ReceiptService.handle)", function()
		T.it("accordé : gemmes et PurchaseId inscrits dans la même écriture, dollars intacts (#736)", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 40)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.latency = 1
			local receipt = server.receipt(1, PACK.productId, "achat-1")
			T.expect(not receipt.done, "attend l'écriture")
			sched.advance(1)
			T.expectEqual(receipt.verdict, "granted")
			T.expectEqual(ds.writes, 1, "une seule écriture")
			T.expectEqual(storedWallet(ds, 1).gems, 100)
			T.expectEqual(storedWallet(ds, 1).dollars, 40)
			T.expect(storedReceipt(ds, 1, "achat-1"), "PurchaseId écrit avec les gemmes")
			T.expectEqual(alice.attributes.Gems, 100)
			T.expectEqual(alice.attributes.Dollars, 40)
		end)

		T.it("pack retiré de la vente (499 R$, #555) : son reçu reste accordé", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 40)
			local server = makeServer(sched, ds)
			server.join(1)
			local receipt = server.receipt(1, 3_732_001_987, "ancien-achat")
			T.expectEqual(receipt.verdict, "granted")
			T.expectEqual(storedWallet(ds, 1).gems, 600)
		end)

		T.it("même reçu rejoué : accordé sans rien ajouter ni écrire", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			server.join(1)
			T.expectEqual(server.receipt(1, PACK.productId, "achat-1").verdict, "granted")
			local again = server.receipt(1, PACK.productId, "achat-1")
			T.expectEqual(again.verdict, "granted")
			T.expect(string.find(again.why, "déjà traité", 1, true) ~= nil)
			T.expectEqual(storedWallet(ds, 1).gems, 100, "crédité une seule fois")
			T.expectEqual(ds.writes, 1)
		end)

		T.it("écriture passée mais signalée en échec : accordé, crédité une seule fois", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			server.join(1)
			ds.commitThenFail = 1
			local receipt = server.receipt(1, PACK.productId, "achat-1")
			sched.advance(10)
			T.expectEqual(receipt.verdict, "granted")
			T.expectEqual(storedWallet(ds, 1).gems, 100)
			T.expectEqual(#storedWallet(ds, 1).receipts, 1)
		end)

		T.it("écriture en échec : NotProcessedYet, rien ajouté ; rejoué plus tard : accordé une fois", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			-- Trois transactions de trois essais, plus la lecture de vérification de chacune
			ds.failures = 12
			local receipt = server.receipt(1, PACK.productId, "achat-1")
			sched.advance(40)
			T.expect(receipt.done)
			T.expectEqual(receipt.verdict, "retry")
			T.expectEqual(storedWallet(ds, 1).gems, 0)
			T.expect(not storedReceipt(ds, 1, "achat-1"))
			T.expectEqual(alice.attributes.Dollars, 0)
			-- Roblox rejoue le reçu (nouvel achat, reconnexion)
			local replay = server.receipt(1, PACK.productId, "achat-1")
			sched.advance(10)
			T.expectEqual(replay.verdict, "granted")
			T.expectEqual(storedWallet(ds, 1).gems, 100)
		end)

		T.it("une écriture en échec puis réussie au tour suivant : accordé, crédité une fois", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			server.join(1)
			ds.failures = 4 -- la première transaction échoue (trois essais et la vérification)
			local receipt = server.receipt(1, PACK.productId, "achat-1")
			sched.advance(30)
			T.expectEqual(receipt.verdict, "granted")
			T.expectEqual(storedWallet(ds, 1).gems, 100)
		end)

		T.it("joueur absent du serveur : NotProcessedYet, rien écrit", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local receipt = server.receipt(2, PACK.productId, "achat-1")
			T.expectEqual(receipt.verdict, "retry")
			T.expect(string.find(receipt.why, "absent", 1, true) ~= nil)
			T.expectEqual(ds.writes, 0)
		end)

		T.it("joueur parti pendant le chargement : NotProcessedYet", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			ds.latency = 5
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local receipt = server.receipt(1, PACK.productId, "achat-1")
			sched.advance(1)
			server.leave(alice)
			sched.advance(20)
			T.expectEqual(receipt.verdict, "retry")
			T.expect(not storedReceipt(ds, 1, "achat-1"))
		end)

		T.it("produit inconnu ou PurchaseId invalide : NotProcessedYet, rien écrit", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			server.join(1)
			local unknown = server.receipt(1, 1, "achat-1")
			T.expectEqual(unknown.verdict, "retry")
			T.expect(string.find(unknown.why, "produit inconnu", 1, true) ~= nil)
			T.expectEqual(server.receipt(1, PACK.productId, "").verdict, "retry")
			T.expectEqual(ds.writes, 0)
		end)

		T.it("reçu à la connexion : attend la fin du chargement, puis accordé", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			ds.latency = 3
			local server = makeServer(sched, ds)
			server.join(1)
			local receipt = server.receipt(1, PACK.productId, "achat-1")
			sched.advance(2)
			T.expect(not receipt.done, "chargement pas fini")
			sched.advance(10)
			T.expectEqual(receipt.verdict, "granted")
			T.expectEqual(storedWallet(ds, 1).gems, 100)
		end)

		T.it("chargement en échec (sauvegarde coupée) : NotProcessedYet, rien écrit", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			ds.failures = 3
			local server = makeServer(sched, ds)
			server.join(1)
			local receipt = server.receipt(1, PACK.productId, "achat-1")
			sched.advance(40)
			T.expectEqual(receipt.verdict, "retry")
			T.expectEqual(ds.writes, 0)
		end)

		T.it(
			"deux serveurs traitent le même reçu en même temps : crédité une seule fois, accordé des deux côtés",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				local serverA = makeServer(sched, ds)
				local serverB = makeServer(sched, ds)
				serverA.join(1)
				serverB.join(1)
				ds.latency = 1
				local onA = serverA.receipt(1, PACK.productId, "achat-1")
				local onB = serverB.receipt(1, PACK.productId, "achat-1")
				sched.advance(5)
				T.expectEqual(onA.verdict, "granted")
				T.expectEqual(onB.verdict, "granted")
				T.expectEqual(storedWallet(ds, 1).gems, 100)
				T.expectEqual(#storedWallet(ds, 1).receipts, 1)
			end
		)

		T.it("deux reçus différents sur deux serveurs : les deux crédités", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local serverA = makeServer(sched, ds)
			local serverB = makeServer(sched, ds)
			serverA.join(1)
			serverB.join(1)
			ds.latency = 1
			serverA.receipt(1, PACK.productId, "achat-1")
			serverB.receipt(1, Packs.byId("pack.5000").productId, "achat-2")
			sched.advance(5)
			T.expectEqual(storedWallet(ds, 1).gems, 1100)
		end)

		T.it(
			"joueur restreint : prompt refusé, reçu arrivé quand même accordé et signalé, caisse refusée",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				seed(ds, 1, 600)
				local server = makeServer(sched, ds)
				server.policy.restricted[1] = true
				local alice = server.join(1)
				local reply, pack = server.Receipts.promptFor(alice, PACK.id)
				T.expectEqual(reply.reason, "region")
				T.expectEqual(pack, nil, "pas de prompt")
				T.expectEqual(alice.attributes.PaidRandomRestricted, true, "attribut publié")
				local receipt = server.receipt(1, PACK.productId, "achat-store")
				T.expectEqual(receipt.verdict, "granted", "Robux jamais remboursés : crédits accordés")
				T.expect(string.find(receipt.extra, "restreint", 1, true) ~= nil, "signalé dans le journal")
				local writes = ds.writes
				local buy = server.buy(alice, PREMIUM, ROLL_IMPACT)
				T.expectEqual(buy.reply.ok, false)
				T.expectEqual(buy.reply.reason, "region")
				T.expectEqual(ds.writes, writes, "rien d'écrit")
				T.expectEqual(storedBalance(ds, 1, "gems"), 100, "ni débit ni skin")
			end
		)

		T.it("joueur non restreint (Studio) : prompt accepté pour un pack connu, refusé pour un inconnu", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds, { studio = true })
			local alice = server.join(1)
			local reply, pack = server.Receipts.promptFor(alice, PACK.id)
			T.expectEqual(reply.ok, true)
			T.expectEqual(pack and pack.productId, PACK.productId)
			T.expectEqual(alice.attributes.PaidRandomRestricted, false)
			T.expectEqual(server.Receipts.promptFor(alice, "pack.inconnu").reason, "unknown")
			local retired, offered = server.Receipts.promptFor(alice, "pack.3000")
			T.expectEqual(retired.reason, "unknown", "pack retiré de la vente (#555) : plus proposé")
			T.expectEqual(offered, nil)
		end)

		T.it("hors Studio avec des ids provisoires : prompt refusé `unavailable`", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local reply, pack = server.Receipts.promptFor(alice, PACK.id)
			T.expectEqual(reply.reason, if Packs.isReady() then nil else "unavailable")
			T.expectEqual(pack ~= nil, Packs.isReady())
		end)

		T.it(
			"chargement en échec (sauvegarde coupée) : prompt refusé `loading`, pas de pack payé pour rien",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				ds.failures = 3
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				sched.advance(40)
				local reply, pack = server.Receipts.promptFor(alice, PACK.id)
				T.expectEqual(reply.reason, "loading")
				T.expectEqual(pack, nil)
			end
		)

		T.it("solde près du plafond : prompt refusé `full` (le reçu resterait en attente)", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, Wallet.MAX_BALANCE - 50)
			local server = makeServer(sched, ds, { studio = true })
			local alice = server.join(1)
			T.expectEqual(server.Receipts.promptFor(alice, PACK.id).reason, "full")
		end)

		T.it("PolicyService en échec à l'arrivée : redemandé d'office, sans nouvel appel du client", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			server.policy.fail = true
			server.Receipts.promptFor(alice, PACK.id)
			T.expectEqual(alice.attributes.PaidRandomRestricted, true)
			server.policy.fail = false
			sched.advance(31)
			T.expectEqual(alice.attributes.PaidRandomRestricted, false, "attribut rendu sans action du joueur")
			sched.advance(100)
			T.expectEqual(server.policy.calls, 2, "plus redemandé une fois lu")
		end)

		T.it("PolicyService en échec : restreint, réponse gardée 30 s puis redemandée", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 0, 1000)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			server.policy.fail = true
			T.expectEqual(server.buy(alice, PREMIUM, ROLL_IMPACT).reply.reason, "region")
			T.expect(hasWarning(server, "PolicyService"), "échec signalé")
			server.policy.fail = false
			T.expectEqual(
				server.buy(alice, PREMIUM, ROLL_IMPACT).reply.reason,
				"region",
				"pas redemandé tout de suite"
			)
			T.expectEqual(server.policy.calls, 1)
			sched.advance(31)
			T.expectEqual(server.buy(alice, PREMIUM, ROLL_IMPACT).reply.ok, true)
			-- Réponse lue : gardée pour la session, plus redemandée
			sched.advance(100)
			server.buy(alice, PREMIUM, 10)
			T.expectEqual(server.policy.calls, 2)
		end)

		T.it("demandes simultanées à PolicyService : un seul appel, la même réponse pour tous", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			server.policy.latency = 1
			local answers = {}
			for i = 1, 3 do
				sched.task.spawn(function()
					answers[i] = server.Policy.isRestricted(alice)
				end)
			end
			T.expectEqual(#answers, 0, "tous attendent la réponse")
			sched.advance(1)
			T.expectEqual(server.policy.calls, 1)
			T.expectEqual(answers[1], false)
			T.expectEqual(answers[2], false)
			T.expectEqual(answers[3], false)
		end)

		T.it(
			"PolicyService en échec : le reçu n'est pas noté « restreint », un seul avertissement par série",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				server.policy.fail = true
				server.Receipts.promptFor(alice, PACK.id)
				sched.advance(95) -- trois nouveaux essais en échec
				local receipt = server.receipt(1, PACK.productId, "achat-1")
				T.expectEqual(receipt.verdict, "granted")
				T.expect(string.find(receipt.extra, "restreint", 1, true) == nil, "échec ≠ restreint par Roblox")
				local count = 0
				for _, line in server.warnings do
					if string.find(line, "PolicyService", 1, true) then
						count += 1
					end
				end
				T.expectEqual(count, 1)
				T.expect(server.policy.calls >= 4, "redemandé toutes les 30 s")
			end
		)

		T.it("reçu d'un joueur dont la restriction n'est pas connue : n'attend pas PolicyService", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			server.join(1)
			server.policy.latency = 10
			local receipt = server.receipt(1, PACK.productId, "achat-1")
			T.expect(receipt.done, "accordé sans attendre")
			T.expectEqual(receipt.verdict, "granted")
			T.expectEqual(server.policy.calls, 0)
		end)

		T.it(
			"doublon d'une caisse payée en gemmes achetées : remboursé en dollars, jamais en gemmes (#736)",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				seed(ds, 1, 0, 600, { "skin.awp.mue" })
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				local buy = server.buy(alice, PREMIUM, ROLL_IMPACT)
				T.expectEqual(buy.reply.refund, 8000)
				T.expectEqual(storedWallet(ds, 1).gems, 500)
				T.expectEqual(storedWallet(ds, 1).dollars, 8000)
			end
		)
	end)

	T.describe("Shop coupé (#744, EconomyRules.SHOP_ENABLED)", function()
		T.it("missions du jour (#731) : dollars toujours donnés, comme les gains en jouant", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 40, 100)
			local server = makeServer(sched, ds, { studio = true, shopOff = true })
			local alice = server.join(1)
			local reply = server.Missions.claim(alice, "login")
			T.expectEqual(reply.ok, true)
			T.expectEqual(storedBalance(ds, 1), 10040)
			T.expectEqual(storedBalance(ds, 1, "gems"), 100)
		end)

		T.it("prompt d'un pack refusé `disabled` (même dans Studio), reçu déjà payé toujours accordé", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 40)
			local server = makeServer(sched, ds, { studio = true, shopOff = true })
			local alice = server.join(1)
			local reply, pack = server.Receipts.promptFor(alice, PACK.id)
			T.expectEqual(reply.reason, "disabled")
			T.expectEqual(pack, nil, "pas de prompt")
			local receipt = server.receipt(1, PACK.productId, "achat-avant-744")
			T.expectEqual(receipt.verdict, "granted", "Robux jamais gardés sans rien donner")
			T.expectEqual(storedWallet(ds, 1).gems, 100)
		end)
	end)

	T.describe("Niveau de compte (#728, LevelService)", function()
		local Level = Loader.new({}):require("src/shared/LevelRules")
		local Fragment = Loader.new({}):require("src/shared/FragmentRules")

		-- Cette méthode permet de lancer le crédit d'une manche (bloquant) dans sa propre coroutine lorsqu'un test le
		-- demande ; renvoie un état rempli à la fin (`done`, `status`, `result`).
		local function credit(server, sched, player, key: string, gain: number)
			local state = { done = false, status = nil, result = nil }
			sched.task.spawn(function()
				state.status, state.result = server.Levels.creditRound(player, key, gain)
				state.done = true
			end)
			return state
		end

		-- Cette méthode permet de lancer l'ouverture d'une caisse de palier dans sa propre coroutine lorsqu'un test la
		-- demande ; renvoie un état rempli à la fin (`done`, `reply`).
		local function openTier(server, sched, player, crateId: string, roll: number?)
			server.rolls.value = roll or 0
			local state = { done = false, reply = nil }
			sched.task.spawn(function()
				state.reply = server.Levels.openTierCrate(player, crateId)
				state.done = true
			end)
			return state
		end

		-- Cette méthode permet de lire la progression stockée d'un joueur dans le faux DataStore lorsqu'un test la vérifie.
		local function storedProgress(ds, userId: number)
			local record = ds.data[tostring(userId)]
			return record and record.progress
		end

		T.it(
			"fin de manche : XP écrite côté serveur, attributs publiés, gardée entre sessions et serveurs",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				seed(ds, 1, 1000)
				local server = makeServer(sched, ds)
				local alice = server.join(1)
				T.expectEqual(alice.attributes.AccountXp, 0, "enregistrement v4 : progression de départ")
				T.expectEqual(alice.attributes.AccountLevel, 1)
				server.Levels.onRoundEnd({
					{ player = alice, played = true, playerKills = 2, botKills = 1, beaten = 1 },
				})
				sched.advance(1)
				-- 100 + 20 + 18 + 10 + 25
				T.expectEqual(storedProgress(ds, 1).xp, 173)
				T.expectEqual(ds.data["1"].schemaVersion, 7, "schéma relevé à l'écriture")
				T.expectEqual(storedWallet(ds, 1).dollars, 1000, "dollars intacts")
				T.expectEqual(alice.attributes.RoundXp, 173)
				T.expectEqual(alice.attributes.AccountXp, 173)
				-- Session suivante, autre serveur : relu
				server.leave(alice)
				sched.advance(60)
				local other = makeServer(sched, ds)
				local again = other.join(1)
				T.expectEqual(again.attributes.AccountXp, 173)
				T.expectEqual(again.attributes.AccountLevel, 1)
			end
		)

		T.it("XP écrite après la réapparition dans la manche suivante : stockée, RoundXp pas publié", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.latency = 3
			server.Levels.onRoundEnd({ { player = alice, played = true, playerKills = 0, botKills = 0, beaten = 0 } })
			-- Manche suivante : réapparition avant la fin de l'écriture
			sched.advance(1)
			server.Levels.onSpawn(alice)
			sched.advance(10)
			T.expectEqual(storedProgress(ds, 1).xp, 100)
			T.expectEqual(alice.attributes.AccountXp, 100)
			T.expectEqual(alice.attributes.RoundXp, nil, "pas rejouée sur l'écran de fin suivant")
		end)

		T.it("AFK (manche non jouée) : aucune XP, aucune écriture", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			-- XP d'une manche d'avant restée affichée : effacée à la fin de la manche suivante
			alice.attributes.RoundXp = 100
			server.Levels.onRoundEnd({ { player = alice, played = false, playerKills = 0, botKills = 0, beaten = 0 } })
			sched.advance(60)
			T.expectEqual(ds.writes, 0)
			T.expectEqual(alice.attributes.RoundXp, nil)
			T.expectEqual(alice.attributes.AccountXp, 0)
		end)

		T.it("fin de manche rejouée (même clé) : XP comptée une seule fois", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			local first = credit(server, sched, alice, "srv:1", 300)
			local second = credit(server, sched, alice, "srv:1", 300)
			sched.advance(1)
			T.expect(first.done and second.done)
			T.expectEqual(first.status, "ok")
			T.expectEqual(second.status, "rejected")
			T.expectEqual(second.result, "duplicate")
			T.expectEqual(storedProgress(ds, 1).xp, 300)
			T.expectEqual(alice.attributes.AccountXp, 300)
			-- Deux manches différentes s'additionnent
			credit(server, sched, alice, "srv:2", 300)
			sched.advance(1)
			T.expectEqual(storedProgress(ds, 1).xp, 600)
		end)

		T.it("deux serveurs créditent la même manche : une seule fois", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local a = makeServer(sched, ds)
			local b = makeServer(sched, ds)
			local onA = a.join(1)
			local onB = b.join(1)
			credit(a, sched, onA, "srv:9", 250)
			credit(b, sched, onB, "srv:9", 250)
			sched.advance(1)
			T.expectEqual(storedProgress(ds, 1).xp, 250)
		end)

		T.it("écriture passée mais signalée en échec : XP comptée une fois, RoundXp publié", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.commitThenFail = 1
			local state = credit(server, sched, alice, "srv:1", 300)
			sched.advance(30)
			T.expect(state.done)
			T.expectEqual(state.status, "ok")
			T.expectEqual(storedProgress(ds, 1).xp, 300)
			T.expectEqual(alice.attributes.RoundXp, 300)
		end)

		T.it("écriture en échec : retentée plus tard, XP gardée", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			-- Trois essais de withRetry échouent (une transaction), puis le DataStore revient
			ds.failures = 4
			local state = credit(server, sched, alice, "srv:1", 300)
			sched.advance(60)
			T.expect(state.done)
			T.expectEqual(state.status, "ok")
			T.expectEqual(storedProgress(ds, 1).xp, 300)
		end)

		T.it("niveau 5 atteint : une caisse basique en attente, passage de niveau signalé", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			credit(server, sched, alice, "srv:1", Level.totalFor(5))
			sched.advance(1)
			T.expectEqual(storedProgress(ds, 1).crates.basic, 1)
			T.expectEqual(alice.attributes.TierCratesBasic, 1)
			T.expectEqual(alice.attributes.TierCratesPremium, 0)
			T.expectEqual(alice.attributes.AccountLevel, 5)
			T.expectEqual(#server.levelUps, 1)
			T.expectEqual(server.levelUps[1].levelBefore, 1)
			T.expectEqual(server.levelUps[1].levelAfter, 5)
		end)

		T.it("caisse de palier ouverte : skin donné et caisse retirée en une écriture, sans débit", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			seed(ds, 1, 700, 3)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			credit(server, sched, alice, "srv:1", Level.totalFor(5))
			sched.advance(1)
			local writes = ds.writes
			local open = openTier(server, sched, alice, BASIC, 0)
			sched.advance(1)
			T.expect(open.done)
			T.expectEqual(open.reply.ok, true, tostring(open.reply.reason))
			T.expectEqual(open.reply.added, true)
			T.expectEqual(ds.writes, writes + 1, "une seule écriture")
			T.expect(storedHas(ds, 1, open.reply.skinId), "skin écrit")
			T.expectEqual(storedProgress(ds, 1).crates.basic, 0, "caisse retirée")
			T.expectEqual(storedWallet(ds, 1).dollars, 700, "rien débité")
			T.expectEqual(storedWallet(ds, 1).gems, 3)
			T.expectEqual(alice.attributes.TierCratesBasic, 0)
			-- Plus de caisse : refus sans écriture
			local again = openTier(server, sched, alice, BASIC, 0)
			sched.advance(1)
			T.expectEqual(again.reply.ok, false)
			T.expectEqual(again.reply.reason, "none")
			T.expectEqual(ds.writes, writes + 1)
		end)

		T.it("caisse de palier : doublon remboursé en dollars, caisse retirée", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local probe = server.join(9)
			-- Skin tiré avec ce tirage, puis le même joueur le possède déjà
			credit(server, sched, probe, "p:1", Level.totalFor(5))
			sched.advance(1)
			local first = openTier(server, sched, probe, BASIC, 0)
			sched.advance(1)
			local skin = first.reply.skinId
			seed(ds, 1, 0, 0, { skin })
			local alice = server.join(1)
			credit(server, sched, alice, "srv:1", Level.totalFor(5))
			sched.advance(1)
			local open = openTier(server, sched, alice, BASIC, 0)
			sched.advance(1)
			T.expectEqual(open.reply.ok, true)
			T.expectEqual(open.reply.skinId, skin)
			T.expectEqual(open.reply.added, false)
			T.expect(open.reply.refund > 0)
			T.expectEqual(storedWallet(ds, 1).dollars, open.reply.refund)
			T.expectEqual(storedProgress(ds, 1).crates.basic, 0)
		end)

		T.it("caisse de palier de l'autre gamme : refus `none` (premium sans palier de 25)", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			credit(server, sched, alice, "srv:1", Level.totalFor(5))
			sched.advance(1)
			local open = openTier(server, sched, alice, PREMIUM, 0)
			sched.advance(1)
			T.expectEqual(open.reply.reason, "none")
			T.expectEqual(storedProgress(ds, 1).crates.basic, 1, "basique gardée")
		end)

		T.it(
			"caisse premium de palier (niveau 25) : ouverte aussi par un joueur restreint (gagnée, pas payée)",
			function()
				local sched = makeScheduler()
				local ds = makeDataStore(sched)
				local server = makeServer(sched, ds)
				server.policy.restricted[1] = true
				local alice = server.join(1)
				credit(server, sched, alice, "srv:1", Level.totalFor(25))
				sched.advance(1)
				T.expectEqual(storedProgress(ds, 1).crates.premium, 1)
				T.expectEqual(storedProgress(ds, 1).crates.basic, 4)
				local calls = server.policy.calls
				local open = openTier(server, sched, alice, PREMIUM, 0)
				sched.advance(1)
				T.expectEqual(open.reply.ok, true, tostring(open.reply.reason))
				T.expectEqual(storedProgress(ds, 1).crates.premium, 0)
				T.expectEqual(storedWallet(ds, 1).gems, 0, "aucune gemme débitée")
				T.expectEqual(server.policy.calls, calls, "PolicyService pas consulté pour une caisse gagnée")
			end
		)

		-- Cette méthode permet de finir une manche gagnée contre `players` − 1 vrais joueurs lorsqu'un test crédite des
		-- fragments (#729).
		local function winRound(server, sched, player, players: number)
			local summary = { player = player, played = true, playerKills = 5, botKills = 9, beaten = players - 1 }
			server.Levels.onRoundEnd({
				setmetatable({ place = 1, players = players, bountyXp = 0 }, { __index = summary }),
			})
			sched.advance(1)
		end

		T.it("fragments (#729) : seul contre des bots, aucun ; avec un vrai joueur, écrits avec l'XP", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			for _ = 1, 20 do
				winRound(server, sched, alice, 1)
			end
			T.expectEqual(storedProgress(ds, 1).fragments.today, 0, "farm de bots")
			T.expectEqual(alice.attributes.RoundFragments, "0|0|players")
			local writes = ds.writes
			winRound(server, sched, alice, 2)
			T.expectEqual(storedProgress(ds, 1).fragments.count, Fragment.BY_PLACE[1])
			T.expectEqual(ds.writes, writes + 1, "une seule écriture avec l'XP")
			T.expectEqual(alice.attributes.Fragments, Fragment.BY_PLACE[1])
			T.expectEqual(alice.attributes.RoundFragments, Fragment.BY_PLACE[1] .. "|0|")
			server.Levels.onSpawn(alice)
			T.expectEqual(alice.attributes.RoundFragments, nil, "effacé à l'apparition")
		end)

		T.it("fragments : plafond du jour tenu entre deux serveurs, rouvert le lendemain", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local a, b = makeServer(sched, ds), makeServer(sched, ds)
			local onA, onB = a.join(1), b.join(1)
			for _ = 1, Fragment.DAILY_CAP do
				winRound(a, sched, onA, 4)
				winRound(b, sched, onB, 4)
			end
			T.expectEqual(storedProgress(ds, 1).fragments.today, Fragment.DAILY_CAP)
			sched.epoch += 86400
			winRound(b, sched, onB, 4)
			T.expectEqual(storedProgress(ds, 1).fragments.today, Fragment.BY_PLACE[1])
		end)

		T.it("fragments : écriture passée mais signalée en échec, comptés une fois", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			ds.commitThenFail = 1
			winRound(server, sched, alice, 2)
			sched.advance(30)
			T.expectEqual(storedProgress(ds, 1).fragments.count, Fragment.BY_PLACE[1])
			T.expectEqual(alice.attributes.RoundFragments, Fragment.BY_PLACE[1] .. "|0|", "gain annoncé quand même")
		end)

		T.it("10 fragments : une caisse basique en attente, ouverte au shop, doublon remboursé", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local server = makeServer(sched, ds)
			local alice = server.join(1)
			-- Cette méthode permet de créditer des fragments jusqu'à la caisse suivante lorsque le test en a besoin.
			local function earnCrate()
				local before = alice.attributes.TierCratesBasic
				for i = 1, Fragment.PER_CRATE do
					if alice.attributes.TierCratesBasic > before then
						break
					end
					local day = sched.os.time() // 86400
					local gain = { amount = Fragment.BY_PLACE[1], day = day }
					sched.task.spawn(server.Levels.creditRound, alice, `f:{sched.now}:{i}`, 1, nil, gain)
					sched.advance(1)
				end
				T.expectEqual(alice.attributes.TierCratesBasic, before + 1)
			end
			earnCrate()
			local first = openTier(server, sched, alice, BASIC, 0)
			sched.advance(1)
			T.expectEqual(first.reply.added, true)
			earnCrate()
			local second = openTier(server, sched, alice, BASIC, 0)
			sched.advance(1)
			T.expectEqual(second.reply.skinId, first.reply.skinId)
			T.expectEqual(second.reply.added, false)
			T.expect(second.reply.refund > 0)
			T.expectEqual(storedWallet(ds, 1).dollars, second.reply.refund)
			T.expectEqual(storedProgress(ds, 1).crates.basic, 0)
		end)

		T.it("caisse ouverte sur un autre serveur entre-temps : refus `none`, rien d'écrit", function()
			local sched = makeScheduler()
			local ds = makeDataStore(sched)
			local a = makeServer(sched, ds)
			local onA = a.join(1)
			credit(a, sched, onA, "srv:1", Level.totalFor(5))
			sched.advance(1)
			local b = makeServer(sched, ds)
			local onB = b.join(1)
			T.expectEqual(onB.attributes.TierCratesBasic, 1)
			local first = openTier(b, sched, onB, BASIC, 0)
			sched.advance(1)
			T.expectEqual(first.reply.ok, true)
			local writes = ds.writes
			-- Le serveur A croit encore avoir la caisse : l'écriture relit le stocké et refuse
			local second = openTier(a, sched, onA, BASIC, 0)
			sched.advance(1)
			T.expectEqual(second.reply.ok, false)
			T.expectEqual(second.reply.reason, "none")
			T.expectEqual(ds.writes, writes)
			T.expectEqual(storedProgress(ds, 1).crates.basic, 0)
		end)
	end)
end
