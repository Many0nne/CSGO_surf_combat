return function(T, Loader)
	local loader = Loader.new()
	local Layout = loader:require("src/shared/TutorialLayout")
	local Config = loader:require("src/shared/MovementConfig")

	-- Cette méthode permet de retrouver une pièce du plan par son nom et son étape lorsque le test en vérifie une.
	local function find(name: string, x: number): any
		for _, part in Layout.parts() do
			if part.name == name and math.abs(part.cframe.Position.X - x) < 200 then
				return part
			end
		end
		return nil
	end

	local surfX = Layout.stageOrigin("surf").X

	T.describe("TutorialLayout rampe de surf", function()
		local ramp = find("Ramp", surfX)

		T.it("a une face surfable tournée vers la gauche (normale entre mur et sol marchable)", function()
			T.expectEqual(ramp ~= nil, true)
			local size = ramp.size
			local normal = ramp.cframe:VectorToWorldSpace(Vector3.new(0, size.Z, -size.Y).Unit)
			T.expectEqual(normal.Y < Config.SURF_NORMAL_Y, true)
			T.expectEqual(normal.Y > Config.SURF_NORMAL_MIN, true)
			T.expectEqual(normal.X < -0.7, true)
			-- Pente dans les 50-62° conseillés (docs/maps.md)
			local slope = math.deg(math.acos(normal.Y))
			T.expectEqual(slope >= 50 and slope <= 62, true)
		end)

		T.it(
			"descend sur sa longueur : crête au début juste sous la plateforme de départ, plus bas au bout",
			function()
				local r = Layout.SURF.ramp
				local origin = Layout.stageOrigin("surf")
				-- X local vers l'avant (-Z) et vers le bas : le début de la rampe est en -X local
				local ridgeStart = ramp.cframe * Vector3.new(-ramp.size.X / 2, ramp.size.Y / 2, ramp.size.Z / 2)
				local ridgeEnd = ramp.cframe * Vector3.new(ramp.size.X / 2, ramp.size.Y / 2, ramp.size.Z / 2)
				T.expectNear((ridgeStart - origin).Y, r.ridgeStart, 1e-3)
				T.expectNear((ridgeStart - origin).Z, r.zStart, 1e-3)
				T.expectNear((ridgeStart - origin).X, 0, 1e-3)
				T.expectNear((ridgeEnd - origin).Y, r.ridgeStart - r.drop, 1e-3)
				T.expectNear((ridgeEnd - origin).Z, r.zStart - r.run, 1e-3)
			end
		)
	end)

	T.describe("TutorialLayout surf sans raccourci", function()
		T.it("met la plateforme d'arrivée à plus de 250 studs du bord de départ", function()
			local s = Layout.SURF
			local startEdge = s.start.z - s.start.size.Z / 2
			local goalNear = s.ramp.zStart - s.ramp.run - s.gap
			T.expectEqual(startEdge - goalNear >= 250, true)
		end)

		T.it("met le dessus de l'arrivée sous le bas de la face de la rampe (on y descend en sortant)", function()
			local r = Layout.SURF.ramp
			T.expectEqual(Layout.goalTop() < r.ridgeStart - r.drop - r.height, true)
		end)
	end)

	T.describe("TutorialLayout départs et sorties", function()
		T.it("pose chaque départ au-dessus d'un sol, dans son étape, sans être sorti", function()
			for _, stage in Layout.STAGES do
				local pos = Layout.startCFrame(stage).Position
				T.expectEqual(Layout.stageAt(pos), stage)
				T.expectEqual(Layout.isOut(stage, pos), false)
				T.expectEqual(Layout.inGoal(pos), false)
				local floorName = if stage == "surf" then "Start" else "Floor"
				local floor = find(floorName, pos.X)
				local top = floor.cframe.Position.Y + floor.size.Y / 2
				T.expectNear(pos.Y - top, Layout.ROOT_ABOVE_FLOOR, 1e-3)
				local local_ = floor.cframe:PointToObjectSpace(pos)
				T.expectEqual(math.abs(local_.X) < floor.size.X / 2, true)
				T.expectEqual(math.abs(local_.Z) < floor.size.Z / 2, true)
			end
		end)

		T.it("sort après une chute ou au bout de la piste", function()
			local bhop = Layout.startCFrame("bhop").Position
			T.expectEqual(Layout.isOut("bhop", bhop - Vector3.new(0, 40, 0)), true)
			T.expectEqual(Layout.isOut("bhop", bhop - Vector3.new(0, 0, Layout.BHOP.length - 10)), true)
			T.expectEqual(Layout.isOut("bhop", bhop - Vector3.new(0, 0, 200)), false)
			local surf = Layout.startCFrame("surf").Position
			T.expectEqual(Layout.isOut("surf", surf - Vector3.new(0, 60, 0)), false)
			T.expectEqual(Layout.isOut("surf", surf - Vector3.new(0, 200, 0)), true)
		end)

		T.it("reconnaît une racine posée sur la plateforme d'arrivée", function()
			local origin = Layout.stageOrigin("surf")
			local s = Layout.SURF
			local z = s.ramp.zStart - s.ramp.run - s.gap - 20
			local onPad = origin + Vector3.new(s.goal.x, Layout.goalTop() + Layout.ROOT_ABOVE_FLOOR, z)
			T.expectEqual(Layout.inGoal(onPad), true)
			T.expectEqual(Layout.inGoal(onPad + Vector3.new(0, 30, 0)), false)
			T.expectEqual(Layout.inGoal(onPad + Vector3.new(0, 0, 40)), false)
		end)

		T.it("ne reconnaît aucune étape près des maps", function()
			T.expectEqual(Layout.stageAt(Vector3.new(0, 10, 0)), nil)
		end)
	end)
end
