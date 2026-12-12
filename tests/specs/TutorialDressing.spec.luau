return function(T, Loader)
	local loader = Loader.new()
	local ok, Dressing = pcall(function()
		return loader:require("src/server/TutorialDressing")
	end)
	local Layout = loader:require("src/shared/TutorialLayout")

	T.describe("TutorialDressing quai de Radoub", function()
		T.it("se charge hors de Roblox", function()
			T.expectEqual(ok, true)
		end)
		if not ok then
			return
		end

		T.it(
			"pose la façade du quai contre le muret gauche du bhop et les bornes sur la piste, près du muret droit",
			function()
				local copy = Dressing.copies()[1]
				T.expectEqual(copy.stage, "bhop")
				local frame = Layout.stageFrame("bhop")
				local w = Layout.BHOP.width
				-- Face avant de la façade (z = 35,95 de Radoub) au début du quai
				local facade = frame:PointToObjectSpace(copy.frame * Vector3.new(-2035, 84, 35.95))
				T.expectNear(facade.X, -w / 2 - 2, 0.01)
				T.expectNear(facade.Y, 0, 0.01)
				T.expectNear(facade.Z, 0, 0.01)
				-- Une borne d'amarrage (z = 88,4) : sur la piste, entre l'axe et le muret droit
				local bollard = frame:PointToObjectSpace(copy.frame * Vector3.new(-1769, 86, 88.4))
				T.expectEqual(bollard.X > 15 and bollard.X < w / 2 - 1.6, true)
				-- La fin du hangar avance vers l'avant de la piste (-Z)
				T.expectEqual(frame:PointToObjectSpace(copy.frame * Vector3.new(-1530, 84, 35.95)).Z < -500, true)
			end
		)

		T.it("borde le strafe de la façade des deux côtés, sur toute sa longueur", function()
			local frame = Layout.stageFrame("strafe")
			local w, l = Layout.STRAFE.width, Layout.STRAFE.length
			local reach = { [-1] = 0, [1] = 0 }
			for _, copy in Dressing.copies() do
				if copy.stage == "strafe" then
					T.expectEqual(copy.facadeOnly, true)
					for _, x in { -2035, -1530 } do
						local p = frame:PointToObjectSpace(copy.frame * Vector3.new(x, 84, 35.95))
						T.expectNear(math.abs(p.X), w / 2 + 2, 0.01)
						local side = if p.X < 0 then -1 else 1
						reach[side] = math.min(reach[side], p.Z)
					end
				end
			end
			T.expectEqual(reach[-1] <= -l, true)
			T.expectEqual(reach[1] <= -l, true)
		end)

		T.it("écarte sols, rampes, portique et cabine, et les bornes le long du strafe", function()
			T.expectEqual(Dressing.isSource("precast", "Part", Vector3.new(-1800, 105, 36), false), true)
			T.expectEqual(Dressing.isSource("Floors", "quay", Vector3.new(-1800, 84, 60), false), false)
			T.expectEqual(Dressing.isSource("Walls", "crane", Vector3.new(-1790, 117, 47), false), false)
			T.expectEqual(Dressing.isSource("Walls", "clad", Vector3.new(-2030, 95, 60), false), false)
			T.expectEqual(Dressing.isSource("Quays", "Part", Vector3.new(-1769, 86, 88.4), false), true)
			T.expectEqual(Dressing.isSource("Quays", "Part", Vector3.new(-1769, 86, 88.4), true), false)
			T.expectEqual(Dressing.isSource("Quays", "Part", Vector3.new(-2086, 86, 88.4), false), false)
		end)
	end)
end
