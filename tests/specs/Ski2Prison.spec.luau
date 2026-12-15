-- Prison de Ski2 (#743) : barreaux sans collision, panneaux qui arrêtent les corps et que les balles traversent, murs
-- qui s'ouvrent (barreaux escamotés dans la traverse basse), points d'arrivée dans le volume intérieur.
return function(T, Loader)
	local Ski2Prison = Loader.new():require("tools/map/Ski2Prison")
	local MapGeometry = Loader.new():require("src/shared/MapGeometry")

	-- Cette méthode permet de créer (ou retrouver) un dossier enfant, comme MapBuild.folder, lorsqu'un test construit
	-- la prison.
	local function folderOf(parent, name)
		local f = parent:FindFirstChild(name)
		if not f then
			f = Instance.new("Folder")
			f.Name = name
			f.Parent = parent
		end
		return f
	end

	-- Cette méthode permet de construire la prison dans une map vide lorsqu'un test en a besoin.
	local function build()
		local map = Instance.new("Model")
		local geometry = folderOf(map, "Geometry")
		local prison, count = Ski2Prison.build(geometry, folderOf)
		return map, prison, count
	end

	-- Cette méthode permet de dire si un point est dans une pièce (boîte orientée) lorsqu'un test vérifie un volume.
	local function inside(part, p)
		local q = part.CFrame:PointToObjectSpace(p)
		local h = part.Size / 2
		return math.abs(q.X) <= h.X + 1e-3 and math.abs(q.Y) <= h.Y + 1e-3 and math.abs(q.Z) <= h.Z + 1e-3
	end

	T.describe("Ski2Prison.build", function()
		T.it("pose quatre murs de barreaux sans collision, chacun avec un panneau que les balles traversent", function()
			local map, prison = build()
			local walls = prison:FindFirstChild(Ski2Prison.WALLS)
			local transparent = MapGeometry.bulletTransparent(map)
			for _, side in { "North", "South", "East", "West" } do
				local wall = walls:FindFirstChild(side)
				T.expect(wall ~= nil, "mur " .. side)
				local bars, blockers = 0, 0
				for _, p in wall:GetChildren() do
					if p.Name == Ski2Prison.BLOCKER then
						blockers += 1
						T.expect(p.CanCollide and p.CanQuery, "panneau qui arrête les corps (" .. side .. ")")
						T.expectEqual(p.Transparency, 1)
						T.expect(table.find(transparent, p) ~= nil, "panneau traversé par les balles (" .. side .. ")")
					else
						bars += 1
						T.expect(
							not p.CanCollide and not p.CanQuery,
							"barreau sans collision ni requête (" .. side .. ")"
						)
					end
				end
				T.expectEqual(blockers, 1)
				T.expect(bars >= 20, "barreaux sur le mur " .. side)
			end
		end)

		T.it("garde un écart entre barreaux plus étroit que le corps (2 studs)", function()
			local _, prison = build()
			local south = prison[Ski2Prison.WALLS].South
			local xs = {}
			for _, p in south:GetChildren() do
				if p.Name == "Bar" then
					table.insert(xs, p.CFrame.Position.X)
				end
			end
			table.sort(xs)
			for i = 2, #xs do
				T.expect(xs[i] - xs[i - 1] < 2, "écart de " .. (xs[i] - xs[i - 1]))
			end
		end)

		T.it("ouvre les cinq faces, plafond et est compris (#743), et donne la sortie des bots", function()
			local _, prison = build()
			local walls = prison[Ski2Prison.WALLS]
			T.expectEqual(#walls:GetChildren(), 5)
			for _, name in { "North", "South", "East", "West", "Ceiling" } do
				T.expectEqual(walls[name]:GetAttribute(Ski2Prison.OPENS), true)
			end
			T.expectEqual(prison:GetAttribute(Ski2Prison.BOT_EXIT), Vector3.new(0, 0, -1))
		end)

		T.it("rentre les barreaux et les plats du plafond dans les traverses hautes sud et ouest", function()
			local _, prison = build()
			local half = 0.35 -- demi-épaisseur des traverses
			local bars = 0
			for _, p in prison[Ski2Prison.WALLS].Ceiling:GetChildren() do
				if p.Name ~= Ski2Prison.BLOCKER then
					local size = p:GetAttribute(Ski2Prison.OPEN_SIZE)
					local offset = p:GetAttribute(Ski2Prison.OPEN_OFFSET)
					local center = p.CFrame.Position + offset
					local axis = p.CFrame.RightVector
					local a, b = center - axis * (size.X / 2), center + axis * (size.X / 2)
					if p.Name == "Bar" then
						bars += 1
						T.expect(math.max(a.Z, b.Z) <= Ski2Prison.SOUTH + half, "barreau hors de la traverse sud")
					else
						T.expect(math.max(a.X, b.X) <= Ski2Prison.WEST + half, "plat hors de la traverse ouest")
					end
				end
			end
			T.expect(bars >= 40, "barreaux du plafond")
		end)

		T.it("escamote chaque barreau ouvert dans la traverse basse", function()
			local _, prison = build()
			local sillTop = Ski2Prison.FLOOR + 0.6
			for _, p in prison[Ski2Prison.WALLS].West:GetChildren() do
				if p.Name == "Bar" then
					local size = p:GetAttribute(Ski2Prison.OPEN_SIZE)
					local offset = p:GetAttribute(Ski2Prison.OPEN_OFFSET)
					T.expect(typeof(size) == "Vector3" and typeof(offset) == "Vector3", "pose ouverte renseignée")
					local top = p.CFrame.Position.Y + offset.Y + size.X / 2
					local bottom = p.CFrame.Position.Y - p.Size.X / 2
					T.expect(top <= sillTop + 1e-3, "barreau ouvert qui dépasse de la traverse : " .. top)
					T.expectNear(p.CFrame.Position.Y + offset.Y - size.X / 2, bottom, 1e-3)
				end
			end
		end)

		T.it("reprend les noms et attributs lus par le jeu (PrisonRules)", function()
			local PrisonRules = Loader.new():require("src/shared/PrisonRules")
			for _, key in
				{ "FOLDER", "CELL", "ARRIVALS", "WALLS", "BLOCKER", "OPENS", "OPEN_SIZE", "OPEN_OFFSET", "BOT_EXIT" }
			do
				T.expectEqual(Ski2Prison[key], PrisonRules[key])
			end
			local _, prison = build()
			T.expectEqual(PrisonRules.find(prison.Parent.Parent), prison)
		end)

		T.it("pose les points d'arrivée au sol, dans le volume intérieur", function()
			local _, prison = build()
			local cell = prison:FindFirstChild(Ski2Prison.CELL)
			local arrivals = prison:FindFirstChild(Ski2Prison.ARRIVALS):GetChildren()
			T.expectEqual(#arrivals, #Ski2Prison.ARRIVAL_XZ)
			for _, a in arrivals do
				T.expect(inside(cell, a.CFrame.Position), a.Name .. " hors de la prison")
				T.expectNear(a.CFrame.Position.Y - a.Size.Y / 2, Ski2Prison.FLOOR + 0.029, 1e-3)
			end
		end)
	end)
end
