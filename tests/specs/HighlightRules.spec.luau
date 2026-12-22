-- Notation des kills du clip de la partie (#499).
return function(T, Loader)
	local H = Loader.new():require("src/server/HighlightRules")

	local function kill(fields)
		local base = {
			killerId = 1,
			victimId = 2,
			t = 100,
			headshot = false,
			distance = 0,
			flick = false,
			speed = 0,
			killerAirborne = false,
			victimAirborne = false,
			hardWeapon = false,
			streak = 1,
			fall = false,
		}
		for k, v in fields do
			base[k] = v
		end
		return base
	end

	T.describe("HighlightRules.score", function()
		T.it("un triple kill bat un headshot isolé en l'air", function()
			local k1 = kill({ t = 100, victimId = 2 })
			local k2 = kill({ t = 101, victimId = 3 })
			local k3 = kill({ t = 102, victimId = 4 })
			local triple = H.score(k3, { k1, k2 })
			local aerial = H.score(
				kill({ headshot = true, killerAirborne = true, victimAirborne = true, speed = 120, hardWeapon = true }),
				{}
			)
			T.expectEqual(triple > aerial, true)
		end)

		T.it("exclut une mort par chute provoquée", function()
			T.expectEqual(H.score(kill({ fall = true }), {}), nil)
		end)

		T.it("un headshot bat le même kill au corps", function()
			T.expectEqual(H.score(kill({ headshot = true }), {}) > H.score(kill({}), {}), true)
		end)

		T.it("la vitesse et le saut départagent deux kills égaux", function()
			local plain = H.score(kill({ headshot = true }), {})
			local fancy = H.score(kill({ headshot = true, speed = 100, killerAirborne = true }), {})
			T.expectEqual(fancy > plain, true)
		end)

		T.it("ne chaîne pas des kills séparés de plus de la fenêtre", function()
			local old = kill({ t = 100 })
			local now = kill({ t = 100 + H.MULTI_WINDOW + 1, victimId = 3 })
			T.expectEqual(#H.chain({ old }, now), 1)
		end)

		T.it("ne chaîne pas les kills d'un autre tireur", function()
			local other = kill({ killerId = 9, t = 100 })
			T.expectEqual(#H.chain({ other }, kill({ t = 101 })), 1)
		end)

		T.it("la distance et la série sont plafonnées", function()
			local far = H.score(kill({ distance = 100000, streak = 100 }), {})
			T.expectEqual(far, H.DISTANCE_CAP + H.STREAK_CAP)
		end)
	end)

	T.describe("HighlightRules.beats", function()
		T.it("un premier score est retenu, une égalité ne remplace pas", function()
			T.expectEqual(H.beats(10, nil), true)
			T.expectEqual(H.beats(10, 10), false)
			T.expectEqual(H.beats(11, 10), true)
			T.expectEqual(H.beats(nil, 10), false)
		end)
	end)

	T.describe("HighlightRules.spans (découpage du clip)", function()
		-- Cette méthode permet de composer une chaîne de `n` kills espacés de `gap` s lorsqu'un test la découpe.
		local function chainOf(n: number, gap: number)
			local chain = {}
			for i = 1, n do
				table.insert(chain, kill({ t = 50 + (i - 1) * gap }))
			end
			return chain
		end

		-- Cette méthode permet de mesurer la durée totale des plans lorsqu'un test la borne.
		local function lengthOf(spans)
			local total = 0
			for _, span in spans do
				total += span.stop - span.start
			end
			return total
		end

		T.it("garde 3 s avant et 1 s après un kill seul", function()
			local spans = H.spans({ kill({ t = 50 }) })
			T.expectEqual(#spans, 1)
			T.expectEqual(spans[1].start, 47)
			T.expectEqual(spans[1].stop, 51)
		end)

		T.it("coupe le temps mort entre deux kills, approche et chute gardées", function()
			local spans = H.spans(chainOf(2, 3.9))
			T.expectEqual(#spans, 2)
			T.expectNear(spans[1].stop, 50 + H.CUT_TAIL, 1e-9)
			T.expectNear(spans[2].start, 53.9 - H.CUT_LEAD, 1e-9)
			T.expectNear(spans[2].stop, 54.9, 1e-9)
		end)

		T.it("ne coupe pas des kills rapprochés", function()
			T.expectEqual(#H.spans(chainOf(3, H.CUT_LEAD + H.CUT_TAIL + H.MIN_CUT - 0.01)), 1)
		end)

		T.it("6 kills tiennent en 12 à 15 s, quel que soit leur écart", function()
			for _, gap in { 1.7, 2.19, 2.5, 3, 4 } do
				local total = lengthOf(H.spans(chainOf(6, gap)))
				T.expect(total >= 12 and total <= 15.01, string.format("écart %.2f : %.2f s", gap, total))
			end
		end)

		T.it("chaque kill tombe dans un plan, avec son approche, et la durée est bornée", function()
			for n = 1, H.MAX_KILLS do
				for _, gap in { 0.2, 1, 1.59, 1.61, 2.2, 4 } do
					local chain = chainOf(n, gap)
					local spans = H.spans(chain)
					T.expect(lengthOf(spans) <= H.MAX_DURATION, "durée bornée")
					local seen = 0
					for i, span in spans do
						T.expect(i == 1 or span.start - spans[i - 1].stop >= H.MIN_CUT - 1e-9, "coupe franche")
						for _, each in chain do
							if each.t >= span.start and each.t < span.stop then
								seen += 1
							end
						end
					end
					T.expectEqual(seen, n, string.format("%d kills espacés de %.2f s", n, gap))
				end
			end
		end)

		T.it("une chaîne trop longue garde ses MAX_KILLS derniers kills", function()
			local chain = chainOf(H.MAX_KILLS + 3, 1)
			local shown = H.shown(chain)
			T.expectEqual(#shown, H.MAX_KILLS)
			T.expectEqual(shown[#shown], chain[#chain])
			T.expectEqual(#H.shown(chainOf(2, 1)), 2)
		end)

		T.it("le kill écarté par MAX_KILLS n'est pas montré dans l'approche du premier", function()
			for _, gap in { 0.5, 1.5, 2, 3.9 } do
				local chain = chainOf(H.MAX_KILLS + 1, gap)
				local shown, dropped = H.shown(chain)
				T.expectEqual(dropped, chain[1])
				local start = H.spans(shown, dropped)[1].start
				T.expect(start > dropped.t and start < shown[1].t, string.format("écart %.1f", gap))
			end
			local _, none = H.shown(chainOf(H.MAX_KILLS, 1))
			T.expectEqual(none, nil)
		end)
	end)
end
