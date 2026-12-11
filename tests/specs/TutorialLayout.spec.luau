return function(T, Loader)
	local loader = Loader.new()
	local Layout = loader:require("src/shared/TutorialLayout")
	local Config = loader:require("src/shared/MovementConfig")

	-- Cette méthode permet de retrouver une pièce du plan par son nom et son étape lorsque le test en vérifie une.
	local function find(name: string, stage: string): any
		for _, part in Layout.parts() do
			if part.name == name and Layout.stageAt(part.cframe.Position) == stage then
				return part
			end
		end
		return nil
	end

	T.describe("TutorialLayout rampe de surf", function()
		local ramp = find("Ramp", "surf")

		T.it("a une face surfable tournée vers la gauche de la piste (normale entre mur et sol marchable)", function()
			T.expectEqual(ramp ~= nil, true)
			local size = ramp.size
			local normal = ramp.cframe:VectorToWorldSpace(Vector3.new(0, size.Z, -size.Y).Unit)
			T.expectEqual(normal.Y < Config.SURF_NORMAL_Y, true)
			T.expectEqual(normal.Y > Config.SURF_NORMAL_MIN, true)
			local localNormal = Layout.stageFrame("surf"):VectorToObjectSpace(normal)
			T.expectEqual(localNormal.X < -0.7, true)
			-- Pente proche des 50-62° conseillés (docs/maps.md) : 63° une fois la rampe inclinée de 34° dans l'axe, mesurée
			-- surfable en Studio (#702)
			local slope = math.deg(math.acos(normal.Y))
			T.expectEqual(slope >= 50 and slope <= 65, true)
		end)

		T.it(
			"descend pour l'élan puis remonte : crête au début sous la plateforme, creux, bout plus haut que le creux",
			function()
				local r = Layout.SURF.ramp
				local points = Layout.ridgePoints()
				T.expectEqual(#points, #r.profile + 1)
				T.expectNear(points[1].Y, r.ridgeStart, 1e-3)
				T.expectNear(points[1].Z, r.zStart, 1e-3)
				local lowest = Layout.lowestRidge()
				T.expectEqual(lowest.Y < points[1].Y - 40, true)
				T.expectEqual(points[#points].Y > lowest.Y + 15, true)
				-- Premier coin : sa crête part du premier point
				local a = Layout.toLocal(
					"surf",
					ramp.cframe * Vector3.new(-ramp.size.X / 2, ramp.size.Y / 2, ramp.size.Z / 2)
				)
				T.expectNear(a.Y, r.ridgeStart, 1e-3)
				T.expectNear(a.Z, r.zStart, 1e-3)
				T.expectNear(a.X, 0, 1e-3)
			end
		)

		T.it("a des plis doux (au plus 20° de pente d'un segment au suivant)", function()
			local profile = Layout.SURF.ramp.profile
			for i = 2, #profile do
				T.expectEqual(math.abs(profile[i].pitch - profile[i - 1].pitch) <= 20, true)
			end
		end)

		T.it(
			"passe sous la plateforme de départ, qui avance au-dessus de son début (rampe visible du départ)",
			function()
				local s = Layout.SURF
				local startEdge = s.start.z - s.start.size.Z / 2
				T.expectEqual(startEdge < s.ramp.zStart - 10, true)
				local first = s.ramp.profile[1]
				local ridgeAtEdge = s.ramp.ridgeStart + (s.ramp.zStart - startEdge) * math.tan(math.rad(first.pitch))
				T.expectEqual(ridgeAtEdge < -s.start.size.Y - 2, true)
			end
		)
	end)

	T.describe("TutorialLayout surf sans raccourci", function()
		T.it(
			"met la plateforme d'arrivée à plus de 100 studs du bord de départ (saut, bhop et air strafe mesurés en Studio)",
			function()
				local s = Layout.SURF
				local startEdge = s.start.z - s.start.size.Z / 2
				T.expectEqual(startEdge - Layout.goalNearZ() >= 100, true)
			end
		)

		T.it(
			"met l'arrivée bien au-dessus du bas de la face au creux (on ne l'atteint pas en glissant vers le bas)",
			function()
				T.expectEqual(Layout.goalTop() > Layout.lowestRidge().Y - Layout.SURF.ramp.height + 50, true)
			end
		)
	end)

	T.describe("TutorialLayout.parseSurf", function()
		T.it("lit les cotes connues, le profil, et ignore le reste", function()
			local values = Layout.parseSurf("height=60, halfWidth = 39,profile=-20:100/10.5:50,inconnu=3,goalX=-30")
			T.expectEqual(values.height, 60)
			T.expectEqual(values.halfWidth, 39)
			T.expectEqual(values.goalX, -30)
			T.expectEqual(values.inconnu, nil)
			T.expectEqual(#values.profile, 2)
			T.expectEqual(values.profile[1].pitch, -20)
			T.expectEqual(values.profile[2].pitch, 10.5)
			T.expectEqual(values.profile[2].run, 50)
		end)
	end)

	T.describe("TutorialLayout îlots", function()
		T.it("sépare les îlots d'au moins 3 000 studs, tous loin des maps", function()
			for i, a in Layout.STAGES do
				local pa = Layout.stageFrame(a).Position
				T.expectEqual(pa.Z > 20000, true)
				for j, b in Layout.STAGES do
					if i < j then
						T.expectEqual((Layout.stageFrame(b).Position - pa).Magnitude >= 3000, true)
					end
				end
			end
		end)

		T.it("tourne l'avant des pistes dos au soleil couchant", function()
			local forward = Layout.stageFrame("bhop").LookVector
			local sun = Vector3.new(-0.917, 0, -0.399)
			T.expectEqual(forward:Dot(sun) < -0.95, true)
		end)
	end)

	T.describe("TutorialLayout départs et sorties", function()
		T.it("pose chaque départ au-dessus d'un sol, dans son étape, sans être sorti", function()
			for _, stage in Layout.STAGES do
				local pos = Layout.startCFrame(stage).Position
				T.expectEqual(Layout.stageAt(pos), stage)
				T.expectEqual(Layout.isOut(stage, pos), false)
				T.expectEqual(Layout.inGoal(pos), false)
				local floor = find(if stage == "surf" then "Start" else "Floor", stage)
				local local_ = floor.cframe:PointToObjectSpace(pos)
				T.expectNear(local_.Y - floor.size.Y / 2, Layout.ROOT_ABOVE_FLOOR, 1e-3)
				T.expectEqual(math.abs(local_.X) < floor.size.X / 2, true)
				T.expectEqual(math.abs(local_.Z) < floor.size.Z / 2, true)
			end
		end)

		T.it("sort après une chute ou au bout de la piste", function()
			local frame = Layout.stageFrame("bhop")
			T.expectEqual(Layout.isOut("bhop", frame * Vector3.new(0, -40, 0)), true)
			T.expectEqual(Layout.isOut("bhop", frame * Vector3.new(0, 5, -(Layout.BHOP.length - 10))), true)
			T.expectEqual(Layout.isOut("bhop", frame * Vector3.new(0, 5, -200)), false)
			local surf = Layout.stageFrame("surf")
			T.expectEqual(Layout.isOut("surf", surf * Vector3.new(0, -60, 0)), false)
			T.expectEqual(
				Layout.isOut("surf", surf * Vector3.new(0, Layout.lowestRidge().Y - Layout.SURF.ramp.height - 40, 0)),
				true
			)
		end)

		T.it("reconnaît une racine posée sur la plateforme d'arrivée, marge comprise", function()
			local s = Layout.SURF
			local z = Layout.goalNearZ() - 20
			local frame = Layout.stageFrame("surf")
			local onPad = frame * Vector3.new(s.goal.x, Layout.goalTop() + Layout.ROOT_ABOVE_FLOOR, z)
			T.expectEqual(Layout.inGoal(onPad), true)
			T.expectEqual(Layout.inGoal(frame * Vector3.new(s.goal.x, Layout.goalTop() + 35, z)), false)
			local beforePad = frame * Vector3.new(s.goal.x, Layout.goalTop() + 5, z + 25)
			T.expectEqual(Layout.inGoal(beforePad), false)
			T.expectEqual(Layout.inGoal(beforePad, 6), true)
		end)

		T.it("ne reconnaît aucune étape près des maps", function()
			T.expectEqual(Layout.stageAt(Vector3.new(0, 10, 0)), nil)
		end)
	end)

	T.describe("TutorialLayout pièces", function()
		T.it("n'a aucune pièce de plus de 2048 studs (Roblox la tronquerait : sol manquant)", function()
			for _, part in Layout.parts() do
				local s = part.size
				T.expectEqual(math.max(s.X, s.Y, s.Z) <= 2048, true)
			end
		end)

		T.it("couvre toute la piste du strafe de sol, d'un bout à l'autre", function()
			local frame = Layout.stageFrame("strafe")
			for z = 5, -Layout.STRAFE.length, -50 do
				local covered = false
				for _, part in Layout.parts() do
					if part.name == "Floor" then
						local p = part.cframe:PointToObjectSpace(frame * Vector3.new(0, -1, z))
						local h = part.size / 2
						covered = covered or (math.abs(p.X) <= h.X and math.abs(p.Y) <= h.Y and math.abs(p.Z) <= h.Z)
					end
				end
				T.expectEqual(covered, true)
			end
		end)
	end)

	T.describe("TutorialLayout fondu avant le replacement", function()
		T.it("avance la sortie du surf sans jamais la placer au-dessus du bas de la rampe", function()
			local s = Layout.SURF
			local rampBottom = Layout.lowestRidge().Y - s.ramp.height
			local floor = math.min(Layout.goalTop(), rampBottom)
			local frame = Layout.stageFrame("surf")
			local justAbove = frame * Vector3.new(s.start.x, floor - 30 + 10, -100)
			T.expectEqual(Layout.isOut("surf", justAbove), false)
			T.expectEqual(Layout.isOut("surf", justAbove, 25), true)
			-- Seuil avancé encore sous le bas de la rampe : un joueur sur la rampe ne voit jamais le noir
			T.expectEqual(floor - 30 + 25 < rampBottom, true)
		end)
	end)
end
