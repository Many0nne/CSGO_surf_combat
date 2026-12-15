-- Murmures de l'Inspect de MIASMA (#694) : enveloppe validée (fondu d'entrée de 0,08 s, extinction exponentielle de
-- 60 dB sans coupure audible), coupure d'une Inspect interrompue.
return function(T, Loader)
	local Rules = Loader.new():require("src/shared/InspectWhisperRules")
	local schedule = Rules.SCHEDULES.Miasma

	T.describe("InspectWhisperRules : son retenu", function()
		T.it("joue CLUSTER VOCALS 07 en trois occurrences à -6 / -3 / 0 dB, la première à l'appui", function()
			T.expectEqual(schedule.asset, "rbxassetid://9043348152")
			T.expectEqual(#schedule.occurrences, 3)
			T.expectEqual(schedule.occurrences[1].startMarker, nil, "1re occurrence dès l'appui")
			T.expectEqual(schedule.occurrences[1].gainDb, -6)
			T.expectEqual(schedule.occurrences[2].gainDb, -3)
			T.expectEqual(schedule.occurrences[3].gainDb, 0)
			T.expectEqual(schedule.occurrences[3].fadeMarker, "Sursaut", "la dernière s'éteint au sursaut")
		end)
	end)

	T.describe("InspectWhisperRules : enveloppe", function()
		local fade = 2.0

		T.it("monte de 0 au gain en 0,08 s", function()
			T.expectEqual(Rules.amplitude(schedule, 0, 0, nil, fade), 0)
			T.expectNear(Rules.amplitude(schedule, 0, 0.04, nil, fade), 0.5, 1e-9)
			T.expectNear(Rules.amplitude(schedule, 0, 0.08, nil, fade), 1, 1e-9)
			T.expectNear(Rules.amplitude(schedule, -6, 1, nil, fade), 10 ^ (-6 / 20), 1e-9, "gain -6 dB")
		end)

		T.it("s'éteint de 60 dB de façon exponentielle sur la fenêtre, puis se tait", function()
			T.expectNear(Rules.amplitude(schedule, 0, 3, 0, fade), 1, 1e-9, "début de l'extinction")
			T.expectNear(Rules.amplitude(schedule, 0, 3, fade / 2, fade), 10 ^ -1.5, 1e-9, "-30 dB à mi-fenêtre")
			T.expectEqual(Rules.amplitude(schedule, 0, 3, fade, fade), 0)
			-- exponentielle : même rapport d'une image à la suivante (pas de cassure audible)
			local r1 = Rules.amplitude(schedule, 0, 3, 0.5, fade) / Rules.amplitude(schedule, 0, 3, 0.5 + 1 / 60, fade)
			local r2 = Rules.amplitude(schedule, 0, 3, 1.5, fade) / Rules.amplitude(schedule, 0, 3, 1.5 + 1 / 60, fade)
			T.expectNear(r1, r2, 1e-9)
			T.expect(Rules.finished(schedule, fade, fade, nil), "fini en fin de fenêtre")
			T.expect(not Rules.finished(schedule, fade - 0.01, fade, nil), "pas avant")
		end)
	end)

	T.describe("InspectWhisperRules : Inspect interrompue", function()
		T.it("reconnaît une interruption avant la fin de la piste, pas la fin naturelle", function()
			T.expect(Rules.interrupted(2.0, 5.7), "attaque pendant l'Inspect")
			T.expect(not Rules.interrupted(5.69, 5.7), "fin naturelle")
		end)

		T.it("éteint une occurrence coupée en cutFade, depuis son volume du moment", function()
			T.expectEqual(Rules.cutFactor(schedule, nil), 1)
			T.expectEqual(Rules.cutFactor(schedule, 0), 1)
			T.expectNear(Rules.cutFactor(schedule, schedule.cutFade / 2), 10 ^ -1.5, 1e-9)
			T.expectEqual(Rules.cutFactor(schedule, schedule.cutFade), 0)
			T.expect(Rules.finished(schedule, nil, 2, schedule.cutFade), "détruite une fois éteinte")
		end)
	end)
end
