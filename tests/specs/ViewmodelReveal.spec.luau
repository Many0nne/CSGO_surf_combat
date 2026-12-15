return function(T, Loader)
	local Reveal = Loader.new({}):require("src/client/systems/weapon/ViewmodelReveal")

	-- Cette méthode permet de décrire l'état d'une piste comme Roblox le donne (longueur, temps, lecture).
	local function track(length: number, time: number, playing: boolean?)
		return { Length = length, TimePosition = time, IsPlaying = playing ~= false }
	end

	T.describe("ViewmodelReveal.ready (#694, E2b)", function()
		T.it("attend que la piste de sortie ait appliqué sa première pose", function()
			T.expect(not Reveal.ready(track(1.2, 0), 0), "Play vient d'être appelé : pose de repos dans les joints")
			T.expect(Reveal.ready(track(1.2, 0.046), 0.02), "un pas d'animation est passé")
		end)

		T.it("attend le chargement d'une piste pas encore prête (première sortie de la session)", function()
			T.expect(not Reveal.ready(track(0, 0), 0.3), "AWP : 14 images à t = 0 avant chargement")
			T.expect(Reveal.ready(track(1.58, 0.029), 0.33))
		end)

		T.it("ne laisse jamais l'arme invisible : délai de secours", function()
			T.expect(Reveal.ready(track(0, 0), Reveal.TIMEOUT), "asset qui ne se charge pas")
			T.expect(not Reveal.ready(track(0, 0), Reveal.TIMEOUT - 0.01))
		end)

		T.it("montre tout de suite une arme sans piste ou dont la piste est déjà finie", function()
			T.expect(Reveal.ready(nil, 0))
			T.expect(Reveal.ready(track(0.6, 0, false), 0))
		end)
	end)
end
