return function(T, Loader)
	-- Contexte propre à chaque test : MovementPresets réécrit MovementConfig en place
	local function load()
		local loader = Loader.new()
		local Config = loader:require("src/shared/MovementConfig")
		local Presets = loader:require("src/shared/MovementPresets")
		local Air = loader:require("src/shared/movement/PhysicsStepAir")
		return Config, Presets, Air
	end

	T.describe("MovementPresets (#643)", function()
		T.it("joue Actuel par défaut, avec les valeurs de MovementConfig", function()
			local Config, Presets = load()
			T.expectEqual(Presets.active(), Presets.ACTUEL)
			T.expectEqual(Presets.DEFAULT, Presets.ACTUEL)
			for key, value in Presets.values(Presets.ACTUEL) :: any do
				T.expectEqual(Config[key], value, key)
			end
			-- choix de l'utilisateur (#643) : Source avec un air strafe relevé à 4,5
			local source = Presets.values(Presets.SOURCE) :: any
			for key, value in source do
				if key ~= "AIR_SPEED_CAP" then
					T.expectNear(Config[key], value, 1e-4, key .. " comme Source")
				end
			end
			T.expectEqual(Config.AIR_SPEED_CAP, 4.5)
			T.expectEqual(Config.MAX_SPEED_SERVER, 604, "limite dérivée de la chute à 420")
		end)

		T.it("garde le réglage d'avant #643 (Ancien) pour revenir en arrière", function()
			local Config, Presets = load()
			T.expectEqual(Presets.apply(Presets.ANCIEN), true)
			T.expectEqual(Config.GRAVITY, -110)
			T.expectEqual(Config.MAX_FALL_SPEED, 130)
			T.expectEqual(Config.AIR_SPEED_CAP, 6)
			T.expectEqual(Config.JUMP_VELOCITY, 38)
			T.expectEqual(Config.FRICTION, 8)
			T.expectEqual(Config.GROUND_ACCEL, 12)
			T.expectEqual(Config.STOP_SPEED, 2)
			T.expectEqual(Config.NON_JUMP_VELOCITY, 19)
			T.expectEqual(Config.JUMP_TICK_GRAVITY, 0)
			T.expectEqual(Config.SLOW_RISE_FRICTION, 1)
		end)

		T.it("bascule sur Source puis revient exactement sur Actuel", function()
			local Config, Presets = load()
			local before = table.clone(Config)
			T.expectEqual(Presets.apply(Presets.SOURCE), true)
			T.expectEqual(Presets.active(), Presets.SOURCE)
			T.expectNear(Config.GRAVITY, -96, 1e-9)
			T.expectNear(Config.MAX_FALL_SPEED, 420, 1e-9)
			T.expectNear(Config.AIR_SPEED_CAP, 3.6, 1e-9)
			T.expectNear(Config.STOP_SPEED, 9.6, 1e-9)
			T.expectEqual(Config.RUN_SPEED, before.RUN_SPEED, "hors préréglage : inchangé")
			T.expectEqual(Presets.apply(Presets.ACTUEL), true)
			for key, value in before do
				T.expectEqual(Config[key], value, key)
			end
		end)

		T.it("refuse un nom inconnu sans rien changer", function()
			local Config, Presets = load()
			T.expectEqual(Presets.apply("Quake"), false)
			T.expectEqual(Presets.active(), Presets.ACTUEL)
			T.expectEqual(Config.GRAVITY, -96)
			T.expectEqual(Presets.values("Quake"), nil)
		end)

		T.it("fait défiler les préréglages (touche de debug)", function()
			local _, Presets = load()
			T.expectEqual(Presets.nextName(Presets.ACTUEL), Presets.SOURCE)
			T.expectEqual(Presets.nextName(Presets.SOURCE), Presets.ANCIEN)
			T.expectEqual(Presets.nextName(Presets.ANCIEN), Presets.ACTUEL)
			T.expectEqual(Presets.nextName("inconnu"), Presets.DEFAULT)
		end)

		T.it("l'air strafe suit la bascule sans recharger le module", function()
			local _, Presets, Air = load()
			local v = Vector3.new(100, 0, 0)
			-- Cette méthode permet de lire le gain d'un tick d'air strafe perpendiculaire avec le préréglage joué.
			local gain = function()
				return Air.step(v, Vector3.zAxis, 30, 1, 1 / 64).Z
			end
			T.expectNear(gain(), 4.5, 1e-6, "Actuel : plafond 4,5")
			Presets.apply(Presets.SOURCE)
			T.expectNear(gain(), 3.6, 1e-6, "Source : plafond 30 u × 0,12")
			Presets.apply(Presets.ANCIEN)
			T.expectNear(gain(), 6, 1e-6, "Ancien : plafond 6")
		end)

		T.it("Source : saut de 57 u en théorie, 54,65 u à 64 Hz comme CS:GO (tick du saut compris)", function()
			local Config, Presets = load()
			Presets.apply(Presets.SOURCE)
			local s = Presets.SCALE
			T.expectNear(Config.JUMP_VELOCITY ^ 2 / (2 * -Config.GRAVITY), 57 * s, 1e-3, "√(2 g h), h = 57 u")
			-- Cette méthode permet de mesurer la hauteur d'un saut (unités Source) au tick hz dans l'ordre de CharacterMotor :
			-- tick du saut au sol, puis demi-pas, déplacement, demi-pas.
			local function height(hz: number): number
				local dt = 1 / hz
				local vy = Config.JUMP_VELOCITY + Config.GRAVITY * dt * Config.JUMP_TICK_GRAVITY
				local y, top = 0, 0
				repeat
					vy += Config.GRAVITY * 0.5 * dt
					y += vy * dt
					vy += Config.GRAVITY * 0.5 * dt
					top = math.max(top, y)
				until y <= 0
				return top / s
			end
			-- repères publics : 54,65 u à 64 ticks, 55,83 u à 128 (simulateur de longjump CS:GO, sv_jump_impulse)
			T.expectNear(height(64), 54.65, 0.02, "64 Hz")
			T.expectNear(height(128), 55.83, 0.02, "128 Hz")
		end)

		T.it("donne à l'anti-triche, dans Studio, des limites qui couvrent tous les préréglages", function()
			local studio = Loader.new({ RunService = {
				IsStudio = function()
					return true
				end,
			} })
			local Config = studio:require("src/shared/MovementConfig")
			local Presets = studio:require("src/shared/MovementPresets")
			T.expectEqual(Presets.SWITCHABLE, true)
			local guard = Presets.GUARD
			local gravity, jump, fall, fastestFall = -math.huge, -math.huge, math.huge, 0
			for _, name in Presets.NAMES do
				local p = Presets.values(name) :: any
				gravity, jump = math.max(gravity, p.GRAVITY), math.max(jump, p.JUMP_VELOCITY)
				fall, fastestFall = math.min(fall, p.MAX_FALL_SPEED), math.max(fastestFall, p.MAX_FALL_SPEED)
			end
			local fastest = math.sqrt(Config.MAX_HORIZONTAL_SPEED ^ 2 + fastestFall ^ 2)
			T.expect(guard.MAX_SPEED_SERVER >= fastest, "chute à 420 couverte")
			T.expectEqual(guard.MAX_SPEED_SERVER, 604)
			T.expectNear(guard.MAX_DELTA_POS, guard.MAX_SPEED_SERVER * 0.25, 1e-9)
			T.expectEqual(guard.GRAVITY, gravity, "gravité la plus faible")
			T.expectEqual(guard.JUMP_VELOCITY, jump, "saut le plus haut (Ancien, 38)")
			T.expectEqual(guard.MAX_FALL_SPEED, fall, "chute plafonnée la plus lente (Ancien, 130)")
		end)

		T.it("laisse basculer tout le monde dans Studio, seul le créateur en jeu publié", function()
			local _, Presets = load()
			T.expectEqual(Presets.canSwitch(true, 5, 9, true), true, "Studio")
			T.expectEqual(Presets.canSwitch(false, 9, 9, true), true, "créateur du jeu publié")
			T.expectEqual(Presets.canSwitch(false, 5, 9, true), false, "autre joueur")
			T.expectEqual(
				Presets.canSwitch(false, 9, 9, false),
				false,
				"jeu d'un groupe : id de groupe, pas d'un compte"
			)
			T.expectEqual(Presets.playerLimits(false), Presets.GUARD)
			T.expectEqual(Presets.playerLimits(true).MAX_SPEED_SERVER, 604)
		end)

		T.it("garde, hors Studio, les limites du seul préréglage par défaut", function()
			local Config, Presets = load()
			T.expectEqual(Presets.SWITCHABLE, false)
			T.expectEqual(Presets.GUARD.MAX_SPEED_SERVER, Config.MAX_SPEED_SERVER)
			T.expectEqual(Presets.GUARD.MAX_DELTA_POS, Config.MAX_DELTA_POS)
			T.expectEqual(Presets.GUARD.GRAVITY, Config.GRAVITY)
			T.expectEqual(Presets.GUARD.JUMP_VELOCITY, Config.JUMP_VELOCITY)
			T.expectEqual(Presets.GUARD.MAX_FALL_SPEED, Config.MAX_FALL_SPEED)
		end)

		T.it(
			"Source : air strafe divisé par 4 en montée lente, en l'air comme sur une rampe (CategorizePosition)",
			function()
				local Config, Presets, Air = load()
				Presets.apply(Presets.ANCIEN)
				T.expectEqual(Air.surfaceFriction(10, false), 1, "Ancien : jamais réduit")
				T.expectEqual(Air.surfaceFriction(10, true), Config.SURF_FRICTION)
				Presets.apply(Presets.SOURCE)
				T.expectEqual(Air.surfaceFriction(10, false), 0.25, "montée lente en l'air")
				T.expectEqual(Air.surfaceFriction(10, true), 0.25, "montée lente sur une rampe")
				T.expectEqual(
					Air.surfaceFriction(Config.NON_JUMP_VELOCITY + 1, false),
					1,
					"montée rapide : pas de réduction"
				)
				T.expectEqual(Air.surfaceFriction(0, false), 1, "à l'apogée et en descente : pas de réduction")
				T.expectEqual(Air.surfaceFriction(-20, true), Config.SURF_FRICTION)
			end
		)
	end)
end
