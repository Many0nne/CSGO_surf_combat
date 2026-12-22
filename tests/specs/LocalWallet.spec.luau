-- LocalWallet (#391, deux monnaies depuis #736) : soldes lus dans les attributs `Dollars` et `Gems` (nil tant qu'ils ne
-- sont pas chargés, jamais 0 par défaut), écrans prévenus à chaque changement de leur monnaie seulement, restriction des
-- objets aléatoires payants.
return function(T, Loader)
	-- Cette méthode permet de construire un joueur simulé (attributs et signaux) lorsqu'un test démarre.
	local function world(attributes: { [string]: any })
		local signals = {}
		local player = {
			GetAttribute = function(_, name)
				return attributes[name]
			end,
			GetAttributeChangedSignal = function(_, name)
				signals[name] = signals[name] or {}
				return {
					Connect = function(_, fn)
						local conn = { fn = fn, live = true }
						table.insert(signals[name], conn)
						return {
							Disconnect = function()
								conn.live = false
							end,
						}
					end,
				}
			end,
		}
		local wallet = Loader.new({ Players = { LocalPlayer = player } })
			:require("src/client/systems/inventory/LocalWallet")
		return {
			wallet = wallet,
			-- Change un attribut du joueur et prévient les connexions actives de son signal
			setAttribute = function(name: string, value: any)
				attributes[name] = value
				for _, conn in signals[name] or {} do
					if conn.live then
						conn.fn()
					end
				end
			end,
		}
	end

	T.describe("LocalWallet : soldes", function()
		T.it("dollars par défaut, gemmes sur demande ; nil tant que ce n'est pas chargé", function()
			local w = world({ Dollars = 21860, Gems = 100 })
			T.expectEqual(w.wallet.balance(), 21860)
			T.expectEqual(w.wallet.balance("dollars"), 21860)
			T.expectEqual(w.wallet.balance("gems"), 100)
			local empty = world({})
			T.expectEqual(empty.wallet.balance(), nil)
			T.expectEqual(empty.wallet.balance("gems"), nil)
			local broken = world({ Dollars = -5 })
			T.expectEqual(broken.wallet.balance(), nil, "valeur invalide : pas chargé")
		end)

		T.it("observe : appel immédiat puis à chaque changement de sa seule monnaie", function()
			local w = world({ Dollars = 0, Gems = 0 })
			local dollars, gems = {}, {}
			w.wallet.observe(function(value)
				table.insert(dollars, value)
			end)
			w.wallet.observe(function(value)
				table.insert(gems, value)
			end, "gems")
			w.setAttribute("Dollars", 5000)
			w.setAttribute("Gems", 220)
			T.expectEqual(table.concat(dollars, ","), "0,5000")
			T.expectEqual(table.concat(gems, ","), "0,220")
		end)

		T.it("restriction des objets aléatoires payants : nil tant qu'elle n'est pas connue", function()
			local w = world({})
			T.expectEqual(w.wallet.restricted(), nil)
			local seen = {}
			w.wallet.observeRestricted(function(value)
				table.insert(seen, tostring(value))
			end)
			w.setAttribute("PaidRandomRestricted", true)
			T.expectEqual(table.concat(seen, ","), "nil,true")
		end)
	end)
end
