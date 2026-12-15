-- Effet de kill vu du seul tueur (#727) : variantes, contour, taille selon la distance, réserve tournante, éclats.
return function(T, Loader)
	local KillEffectRules = Loader.new():require("src/client/systems/game/KillEffectRules")

	-- Cette méthode permet de fabriquer un tirage au hasard reproductible (suite congruentielle) lorsqu'un test tire
	-- la direction d'un éclat.
	local function seeded(seed: number)
		local state = seed
		return function(min: number, max: number): number
			state = (state * 1103515245 + 12345) % 2147483648
			return min + (max - min) * (state / 2147483648)
		end
	end

	T.describe("KillEffectRules.variant", function()
		T.it("lit V1, V2, V3 (et leur numéro), sinon la variante par défaut", function()
			T.expectEqual(KillEffectRules.variant("V1"), KillEffectRules.VARIANTS.V1)
			T.expectEqual(KillEffectRules.variant("v2"), KillEffectRules.VARIANTS.V2)
			T.expectEqual(KillEffectRules.variant(3), KillEffectRules.VARIANTS.V3)
			local default = KillEffectRules.VARIANTS[KillEffectRules.DEFAULT_VARIANT]
			T.expectEqual(KillEffectRules.variant(nil), default)
			T.expectEqual(KillEffectRules.variant("autre"), default)
		end)

		T.it("V1 contour seul, V2 gerbe seule, V3 les deux", function()
			T.expect(KillEffectRules.VARIANTS.V1.outline and not KillEffectRules.VARIANTS.V1.burst, "V1")
			T.expect(KillEffectRules.VARIANTS.V2.burst and not KillEffectRules.VARIANTS.V2.outline, "V2")
			T.expect(KillEffectRules.VARIANTS.V3.burst and KillEffectRules.VARIANTS.V3.outline, "V3")
		end)
	end)

	T.describe("KillEffectRules.outlineAlpha", function()
		T.it("tient plein, puis s'efface jusqu'à 0 en fin de vie", function()
			T.expectEqual(KillEffectRules.outlineAlpha(0), 1)
			T.expectEqual(KillEffectRules.outlineAlpha(KillEffectRules.OUTLINE_HOLD * 0.99), 1)
			local mid = KillEffectRules.outlineAlpha(KillEffectRules.OUTLINE_HOLD + KillEffectRules.OUTLINE_FADE / 2)
			T.expectNear(mid, 0.5)
			T.expectEqual(KillEffectRules.outlineAlpha(KillEffectRules.outlineLifetime()), 0)
			T.expectEqual(KillEffectRules.outlineAlpha(10), 0)
		end)

		T.it("reste bref : moins d'une seconde en tout", function()
			T.expect(KillEffectRules.outlineLifetime() < 1, "contour bref")
			T.expect(KillEffectRules.BURST_LIFETIME < 1, "gerbe brève")
		end)
	end)

	T.describe("KillEffectRules.burstScale", function()
		T.it("garde une taille à l'écran constante entre les bornes", function()
			T.expectNear(KillEffectRules.burstScale(KillEffectRules.SCALE_REFERENCE), 1)
			T.expectNear(KillEffectRules.burstScale(150) / 150, KillEffectRules.burstScale(60) / 60)
		end)

		T.it("à 200 studs, la gerbe est bien plus grande qu'à 30", function()
			T.expect(KillEffectRules.burstScale(200) >= 6, "lisible à l'AWP de loin")
		end)

		T.it("est bornée de près (couteau) et de très loin", function()
			T.expectEqual(KillEffectRules.burstScale(2), KillEffectRules.SCALE_MIN)
			T.expectEqual(KillEffectRules.burstScale(0), KillEffectRules.SCALE_MIN)
			T.expectEqual(KillEffectRules.burstScale(5000), KillEffectRules.SCALE_MAX)
			T.expectEqual(KillEffectRules.burstScale(0 / 0), 1)
		end)

		T.it("de près, la gerbe reste petite : moins de 2 studs de rayon au couteau", function()
			local reach = KillEffectRules.BURST_RADIUS * KillEffectRules.burstScale(4)
			T.expect(reach < 2, "rayon au couteau " .. reach)
		end)
	end)

	T.describe("KillEffectRules.pick", function()
		T.it("prend la première place libre", function()
			T.expectEqual(KillEffectRules.pick({}, 3, 10, 0.5), 1)
			T.expectEqual(KillEffectRules.pick({ 9.9, nil, 9.8 }, 3, 10, 0.5), 2)
		end)

		T.it("reprend une place dont l'effet est fini", function()
			T.expectEqual(KillEffectRules.pick({ 9.9, 9.0, 9.8 }, 3, 10, 0.5), 2)
		end)

		T.it("toutes occupées : reprend la plus ancienne, jamais plus de `count` effets", function()
			T.expectEqual(KillEffectRules.pick({ 9.9, 9.7, 9.8 }, 3, 10, 0.5), 2)
			-- Trois kills rapprochés puis un quatrième : la plus ancienne est reprise
			local born = {}
			for k = 1, 4 do
				local now = 10 + k * 0.1
				local index = KillEffectRules.pick(born, 3, now, 0.5)
				born[index] = now
			end
			T.expectEqual(born[1], 10.4)
			T.expectEqual(#born, 3)
		end)
	end)

	T.describe("KillEffectRules.shardFrame", function()
		T.it("part du point de la mort et finit effacé", function()
			local travel0, _, transparency0 = KillEffectRules.shardFrame(0)
			T.expectEqual(travel0, 0)
			T.expectEqual(transparency0, 0)
			local travel1, size1, transparency1 = KillEffectRules.shardFrame(1)
			T.expectNear(travel1, 1)
			T.expectNear(size1, 0)
			T.expectNear(transparency1, 1)
		end)

		T.it("la course ne recule jamais", function()
			local last = -1
			for i = 0, 20 do
				local travel = KillEffectRules.shardFrame(i / 20)
				T.expect(travel >= last, "course croissante")
				last = travel
			end
		end)
	end)

	T.describe("KillEffectRules.shardDirection", function()
		T.it("rend des directions unitaires qui penchent vers le tueur et vers le haut en moyenne", function()
			local away = Vector3.new(0, 0, -200)
			local rand = seeded(7)
			local sum = Vector3.zero
			local count = KillEffectRules.SHARDS
			for i = 1, count do
				local d = KillEffectRules.shardDirection(away, i, count, rand)
				T.expectNear(d.Magnitude, 1)
				sum += d
			end
			T.expect(sum.Z > 0, "vers le tueur")
			T.expect(sum.Y > 0, "vers le haut")
		end)

		T.it("s'étale en étoile dans le plan de l'écran", function()
			local away = Vector3.new(0, 0, -50)
			local rand = function(_min: number, _max: number): number
				return 0
			end
			local right = KillEffectRules.shardDirection(away, 1, 4, rand)
			local left = KillEffectRules.shardDirection(away, 3, 4, rand)
			T.expect(right.X * left.X < 0, "de part et d'autre")
		end)

		T.it("supporte un tueur pile au-dessus de la victime", function()
			local d = KillEffectRules.shardDirection(Vector3.new(0, -30, 0), 1, 4, seeded(1))
			T.expectNear(d.Magnitude, 1)
		end)
	end)

	T.describe("KillEffectRules.burstOrigin", function()
		T.it("part devant le corps, côté tueur", function()
			local origin = KillEffectRules.burstOrigin(Vector3.new(0, 0, -200), Vector3.zero)
			T.expectNear(origin.Z, -200 + KillEffectRules.ORIGIN_FORWARD, 1e-3) -- Vector3 en float32
		end)

		T.it("ne dépasse pas la moitié de la distance (couteau collé) et supporte une distance nulle", function()
			local origin = KillEffectRules.burstOrigin(Vector3.new(0, 0, -1), Vector3.zero)
			T.expectNear(origin.Z, -0.5)
			T.expectEqual(KillEffectRules.burstOrigin(Vector3.one, Vector3.one), Vector3.one)
		end)
	end)
end
