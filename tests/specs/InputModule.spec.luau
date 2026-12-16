-- Tir et visée tenus (#473) : InputModule suit les vraies touches (souris, manette, tactile) pour que WeaponSystem
-- répète l'action tant que l'une d'elles est tenue.
return function(T, Loader)
	local roblox = require("@lune/roblox")
	local Enum = roblox.Enum

	-- Cette méthode permet de créer un faux signal lorsque le test déclenche lui-même les entrées.
	local function signal()
		local handlers = {}
		return {
			Connect = function(_, fn)
				table.insert(handlers, fn)
			end,
			fire = function(...)
				for _, fn in handlers do
					fn(...)
				end
			end,
		}
	end

	-- Cette méthode permet de charger un InputModule neuf branché sur une fausse saisie lorsqu'un cas démarre.
	local function load()
		local uis = { InputBegan = signal(), InputEnded = signal(), InputChanged = signal() }
		local globals = {
			Vector2 = roblox.Vector2,
			task = {
				spawn = function(fn, ...)
					fn(...)
				end,
			},
			tick = os.clock,
		}
		local loader = Loader.new({ UserInputService = uis }, globals)
		local InputModule = loader:require("src/client/input/InputModule")
		return InputModule, uis, loader.Enum
	end

	-- Cette méthode permet de simuler un appui clavier lorsque la touche vient du même Enum que le module chargé.
	local function key(Enum_: any, name: string)
		return { UserInputType = Enum_.UserInputType.Keyboard, KeyCode = Enum_.KeyCode[name] }
	end

	local function mouse(n: number)
		return { UserInputType = (Enum.UserInputType :: any)["MouseButton" .. n], KeyCode = Enum.KeyCode.Unknown }
	end
	local function pad(name: string)
		return { UserInputType = Enum.UserInputType.Gamepad1, KeyCode = (Enum.KeyCode :: any)[name] }
	end

	T.describe("InputModule.isPointerHeld", function()
		T.it("tient le tir du clic gauche jusqu'au relâchement", function()
			local InputModule, uis = load()
			uis.InputBegan.fire(mouse(1), false)
			T.expectEqual(InputModule.isPointerHeld("fire"), true, "clic tenu")
			T.expectEqual(InputModule.isPointerHeld("aim"), false, "visée non tenue")
			uis.InputEnded.fire(mouse(1))
			T.expectEqual(InputModule.isPointerHeld("fire"), false, "clic relâché")
		end)

		T.it("ignore un clic capté par l'interface", function()
			local InputModule, uis = load()
			uis.InputBegan.fire(mouse(1), true)
			uis.InputBegan.fire(mouse(2), true)
			T.expectEqual(InputModule.isPointerHeld("fire"), false, "tir")
			T.expectEqual(InputModule.isPointerHeld("aim"), false, "visée")
		end)

		T.it("tient la visée du clic droit et prévient une fois les écouteurs à l'appui", function()
			local InputModule, uis = load()
			local calls = 0
			InputModule.onAim(function()
				calls += 1
			end)
			uis.InputBegan.fire(mouse(2), false)
			T.expectEqual(InputModule.isPointerHeld("aim"), true, "visée tenue")
			T.expectEqual(calls, 1, "un appel à l'appui")
			uis.InputEnded.fire(mouse(2))
			T.expectEqual(InputModule.isPointerHeld("aim"), false, "visée relâchée")
			T.expectEqual(calls, 1, "rien au relâchement")
		end)

		T.it("tient le tir de R2 et la visée de L2 à la manette", function()
			local InputModule, uis = load()
			uis.InputBegan.fire(pad("ButtonR2"), false)
			uis.InputBegan.fire(pad("ButtonL2"), false)
			T.expectEqual(InputModule.isPointerHeld("fire"), true, "R2")
			T.expectEqual(InputModule.isPointerHeld("aim"), true, "L2")
			uis.InputEnded.fire(pad("ButtonR2"))
			uis.InputEnded.fire(pad("ButtonL2"))
			T.expectEqual(InputModule.isPointerHeld("fire"), false, "R2 relâché")
			T.expectEqual(InputModule.isPointerHeld("aim"), false, "L2 relâché")
		end)

		T.it("reste tenu tant qu'une source le tient (souris et tactile)", function()
			local InputModule, uis = load()
			uis.InputBegan.fire(mouse(1), false)
			InputModule.setTouchPointer("fire", true)
			uis.InputEnded.fire(mouse(1))
			T.expectEqual(InputModule.isPointerHeld("fire"), true, "le tactile tient encore")
			InputModule.setTouchPointer("fire", false)
			T.expectEqual(InputModule.isPointerHeld("fire"), false, "plus rien")
		end)

		T.it("le bouton tactile de visée déclenche la visée à l'appui seulement", function()
			local InputModule = load()
			local calls = 0
			InputModule.onAim(function()
				calls += 1
			end)
			InputModule.setTouchPointer("aim", true)
			T.expectEqual(InputModule.isPointerHeld("aim"), true, "tenue")
			InputModule.setTouchPointer("aim", false)
			T.expectEqual(calls, 1, "un appel")
		end)

		T.it("relâche tout à l'ouverture du menu et ne tient rien tant qu'il est ouvert", function()
			local InputModule, uis = load()
			uis.InputBegan.fire(mouse(1), false)
			uis.InputBegan.fire(mouse(2), false)
			InputModule.setSuspended(true)
			T.expectEqual(InputModule.isPointerHeld("fire"), false, "tir relâché")
			T.expectEqual(InputModule.isPointerHeld("aim"), false, "visée relâchée")
			uis.InputBegan.fire(mouse(1), false)
			InputModule.setTouchPointer("aim", true)
			T.expectEqual(InputModule.isPointerHeld("fire"), false, "clic menu ouvert")
			T.expectEqual(InputModule.isPointerHeld("aim"), false, "tactile menu ouvert")
		end)

		T.it("ne tient rien pendant le rejeu d'un parcours", function()
			local InputModule, uis = load()
			InputModule.setVirtual(true)
			uis.InputBegan.fire(mouse(1), false)
			T.expectEqual(InputModule.isPointerHeld("fire"), false, "rejeu")
		end)

		T.it("tient le tir et la visée posés par applyVirtual, et les relâche au tick suivant", function()
			local InputModule = load()
			InputModule.setVirtual(true)
			InputModule.applyVirtual({ fire = true, aim = true }, {})
			T.expectEqual(InputModule.isPointerHeld("fire"), true, "tir rejoué")
			T.expectEqual(InputModule.isPointerHeld("aim"), true, "visée rejouée")
			InputModule.applyVirtual({ fire = true }, {})
			T.expectEqual(InputModule.isPointerHeld("aim"), false, "visée relâchée")
			InputModule.applyVirtual({}, {})
			T.expectEqual(InputModule.isPointerHeld("fire"), false, "tir relâché")
		end)

		T.it("applyVirtual ne tient rien hors rejeu", function()
			local InputModule = load()
			InputModule.applyVirtual({ fire = true }, {})
			T.expectEqual(InputModule.isPointerHeld("fire"), false)
		end)
	end)

	-- Clavier (#572) : le Loader fournit des Enum en cache, les touches simulées retrouvent leur liaison.
	T.describe("InputModule clavier", function()
		T.it("tient le déplacement même quand l'interface a capté l'entrée, jusqu'au relâchement", function()
			local InputModule, uis, E = load()
			uis.InputBegan.fire(key(E, "W"), true)
			T.expectEqual(InputModule.isHeld("forward"), true, "avance tenue (gameProcessed)")
			uis.InputEnded.fire(key(E, "W"))
			T.expectEqual(InputModule.isHeld("forward"), false, "avance relâchée")
		end)

		T.it("ignore le saut quand l'interface a capté l'entrée", function()
			local InputModule, uis, E = load()
			uis.InputBegan.fire(key(E, "Space"), true)
			T.expectEqual(InputModule.isHeld("jump"), false, "saut non tenu")
			T.expectEqual(InputModule.isJumpPressed(), false, "pas de front de saut")
			uis.InputBegan.fire(key(E, "Space"), false)
			T.expectEqual(InputModule.isHeld("jump"), true, "saut tenu hors interface")
			T.expectEqual(InputModule.isJumpPressed(), true, "front de saut")
		end)
	end)

	-- Saisie du chat (#541) : la suspension « chat » coupe toutes les actions, et se cumule avec celle du menu en partie.
	T.describe("InputModule.setSuspended (raisons)", function()
		T.it("relâche une action tenue à l'ouverture du chat et ignore les appuis pendant la saisie", function()
			local InputModule, uis = load()
			InputModule.setTouchAction("forward", true)
			T.expectEqual(InputModule.isHeld("forward"), true, "avance tenue avant")
			InputModule.setSuspended(true, "chat")
			T.expectEqual(InputModule.isHeld("forward"), false, "relâchée à l'ouverture")
			InputModule.setTouchAction("right", true)
			InputModule.setTouchAction("jump", true)
			uis.InputBegan.fire(mouse(1), false)
			T.expectEqual(InputModule.isHeld("right"), false, "déplacement pendant la saisie")
			T.expectEqual(InputModule.isJumpPressed(), false, "saut pendant la saisie")
			T.expectEqual(InputModule.isPointerHeld("fire"), false, "tir pendant la saisie")
			InputModule.setSuspended(false, "chat")
			InputModule.setTouchAction("right", true)
			T.expectEqual(InputModule.isHeld("right"), true, "actions rendues")
		end)

		T.it("les actions ne reviennent qu'une fois le menu et le chat fermés", function()
			local InputModule = load()
			InputModule.setSuspended(true)
			InputModule.setSuspended(true, "chat")
			InputModule.setSuspended(false, "chat")
			InputModule.setTouchAction("forward", true)
			T.expectEqual(InputModule.isHeld("forward"), false, "menu encore ouvert")
			InputModule.setSuspended(false)
			InputModule.setTouchAction("forward", true)
			T.expectEqual(InputModule.isHeld("forward"), true)
		end)
	end)
end
