-- Couronnes du joueur mis à prix (#825), en volume : assemblages de Parts, sans asset publié. Une couronne est construite
-- à la taille 1 (son plus grand diamètre), dessous posé à l'origine, puis mise à l'échelle par Model:ScaleTo. Seule la
-- pièce de base est ancrée et déplacée (BountyMark) : les autres y sont soudées et ne touchent à rien (ni collision, ni
-- rayon, ni ombre).
local BountyCrown = {}

-- Pièce invisible qui remplit la couronne : les éclats naissent dans son volume
BountyCrown.VOLUME = "Volume"

export type Shape = "royal" | "imperial" | "solar"

type Look = { color: Color3, material: Enum.Material }

-- L'or est un plastique lisse éclairé : en Neon, il devient un aplat jaune citron ou orange, sans relief. Sans lumière à
-- elle (`LIGHTS`), la couronne vire au brun à contre-jour. Seules les perles et les rubis luisent (Neon assombri).
local GOLD: Look = { color = Color3.fromRGB(255, 170, 20), material = Enum.Material.SmoothPlastic }
local GOLD_LIT: Look = { color = Color3.fromRGB(255, 190, 50), material = Enum.Material.SmoothPlastic }
local GOLD_PALE: Look = { color = Color3.fromRGB(255, 226, 130), material = Enum.Material.SmoothPlastic }
local GOLD_DARK: Look = { color = Color3.fromRGB(120, 64, 8), material = Enum.Material.SmoothPlastic }
local PEARL: Look = { color = Color3.fromRGB(150, 112, 34), material = Enum.Material.Neon }
local RUBY: Look = { color = Color3.fromRGB(110, 6, 10), material = Enum.Material.Neon }
local VELVET: Look = { color = Color3.fromRGB(176, 18, 34), material = Enum.Material.SmoothPlastic }

-- Lumières autour de la couronne, qui la font briller : nombre, distance à l'axe et hauteur (couronne de taille 1),
-- portée en part de sa largeur
local LIGHTS = 3
local LIGHT_RADIUS, LIGHT_HEIGHT, LIGHT_RANGE = 0.85, 0.4, 1.2
local LIGHT_MAX_RANGE = 60 -- borne de Roblox

local QUARTER = math.pi / 2

-- Cette méthode permet de souder une pièce à la base d'une couronne en construction lorsqu'une forme l'ajoute.
local function add(model: Model, className: string, look: Look, size: Vector3, cframe: CFrame): BasePart
	local part = Instance.new(className :: any) :: BasePart
	part.Name = "Crown"
	part.Size = size
	part.CFrame = cframe
	part.Color = look.color
	part.Material = look.material
	part.Anchored = false
	part.Massless = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	local weld = Instance.new("Weld")
	weld.Part0 = model.PrimaryPart
	weld.Part1 = part
	weld.C0 = cframe
	weld.Parent = part
	part.Parent = model
	return part
end

-- Cette méthode permet d'ajouter une boule lorsqu'une forme a besoin d'une perle ou d'un globe.
local function ball(model: Model, look: Look, diameter: number, position: Vector3)
	local part = add(model, "Part", look, Vector3.one * diameter, CFrame.new(position)) :: Part
	part.Shape = Enum.PartType.Ball
end

-- Cette méthode permet de donner le repère d'un point du tour (-Z vers l'extérieur, évasé de `flare` radians) lorsque
-- des pièces se répartissent en cercle ; `turn` : angle en tours.
local function around(turn: number, radius: number, y: number, flare: number): CFrame
	return CFrame.Angles(0, turn * 2 * math.pi, 0) * CFrame.new(0, y, -radius) * CFrame.Angles(-flare, 0, 0)
end

-- Cette méthode permet d'ajouter un anneau à `count` pans lorsqu'une forme a besoin d'un bandeau ou d'un bourrelet.
local function ring(model: Model, look: Look, count: number, radius: number, y: number, height: number, depth: number)
	local width = 2 * (radius + depth / 2) * math.tan(math.pi / count)
	for i = 1, count do
		add(model, "Part", look, Vector3.new(width, height, depth), around(i / count, radius, y, 0))
	end
end

-- Cette méthode permet d'ajouter une pointe (triangle en deux coins) lorsqu'une forme se découpe en dents ; `at` : milieu
-- de sa base, -Z vers l'extérieur.
local function spike(model: Model, look: Look, at: CFrame, width: number, height: number, depth: number)
	local size = Vector3.new(depth, height, width / 2)
	add(model, "WedgePart", look, size, at * CFrame.new(width / 4, height / 2, 0) * CFrame.Angles(0, -QUARTER, 0))
	add(model, "WedgePart", look, size, at * CFrame.new(-width / 4, height / 2, 0) * CFrame.Angles(0, QUARTER, 0))
end

-- Cette méthode permet d'ajouter une pierre en losange lorsqu'une forme en porte sur son bandeau ou ses pointes.
local function gem(model: Model, look: Look, at: CFrame, size: number, depth: number)
	add(model, "Part", look, Vector3.new(size, size, depth), at * CFrame.Angles(0, 0, math.pi / 4))
end

-- Couronne ouverte classique : bandeau à bourrelets, huit pointes évasées à perles, rubis sur le bandeau
local function royal(model: Model)
	local radius, flare = 0.37, 0.2
	ring(model, GOLD_DARK, 16, radius - 0.02, 0.13, 0.2, 0.05)
	ring(model, GOLD_LIT, 16, radius, 0.035, 0.07, 0.09)
	ring(model, GOLD, 16, radius, 0.13, 0.13, 0.06)
	ring(model, GOLD_LIT, 16, radius, 0.215, 0.05, 0.08)
	for i = 1, 8 do
		local base = around(i / 8, radius, 0.22, flare)
		spike(model, GOLD, base, 0.3, 0.36, 0.05)
		-- Doublure sombre : l'intérieur de la couronne se distingue de l'avant, la forme se lit creuse
		spike(model, GOLD_DARK, base * CFrame.new(0, 0, 0.035), 0.27, 0.32, 0.03)
		ball(model, PEARL, 0.1, (base * CFrame.new(0, 0.39, 0)).Position)
		gem(model, RUBY, around(i / 8, radius + 0.03, 0.125, 0), 0.075, 0.04)
	end
end

-- Couronne fermée : bandeau à pierres, bonnet de velours rouge, quatre arceaux qui se rejoignent sous un globe et sa croix
local function imperial(model: Model)
	local radius = 0.42
	ring(model, GOLD_LIT, 16, radius, 0.04, 0.08, 0.1)
	ring(model, GOLD, 16, radius, 0.13, 0.12, 0.07)
	ring(model, GOLD_LIT, 16, radius, 0.21, 0.05, 0.09)
	local cap = add(model, "Part", VELVET, Vector3.new(0.76, 0.54, 0.76), CFrame.new(0, 0.33, 0))
	local dome = Instance.new("SpecialMesh")
	dome.MeshType = Enum.MeshType.Sphere
	dome.Parent = cap
	-- Profil d'un arceau (rayon, hauteur) : il gonfle, puis plonge vers le centre
	local profile = {
		Vector2.new(0.42, 0.22),
		Vector2.new(0.47, 0.38),
		Vector2.new(0.42, 0.54),
		Vector2.new(0.28, 0.65),
		Vector2.new(0.1, 0.65),
		Vector2.new(0, 0.6),
	}
	for i = 1, 8 do
		local turn = CFrame.Angles(0, i / 8 * 2 * math.pi, 0)
		gem(model, if i % 2 == 0 then RUBY else PEARL, around(i / 8, radius + 0.035, 0.13, 0), 0.08, 0.05)
		for k = 1, #profile - 1 do
			local from = turn * Vector3.new(0, profile[k].Y, -profile[k].X)
			local to = turn * Vector3.new(0, profile[k + 1].Y, -profile[k + 1].X)
			local outward = turn * Vector3.new(0, 0.3, -1)
			local length = (to - from).Magnitude
			local at = CFrame.lookAt((from + to) / 2, to, outward)
			add(model, "Part", GOLD, Vector3.new(0.075, 0.05, length + 0.03), at)
			if k <= 3 then
				ball(model, PEARL, 0.075, to + (to - Vector3.new(0, 0.3, 0)).Unit * 0.03)
			end
		end
	end
	ball(model, GOLD_LIT, 0.17, Vector3.new(0, 0.72, 0))
	add(model, "Part", GOLD_PALE, Vector3.new(0.05, 0.2, 0.05), CFrame.new(0, 0.88, 0))
	add(model, "Part", GOLD_PALE, Vector3.new(0.15, 0.05, 0.05), CFrame.new(0, 0.9, 0))
	add(model, "Part", GOLD_PALE, Vector3.new(0.05, 0.05, 0.15), CFrame.new(0, 0.9, 0))
end

-- Couronne d'emblème, taillée à facettes : cinq grandes lames très évasées, pliées sur leur arête (un pan clair, un pan
-- soutenu), et cinq dents courtes entre elles
local function solar(model: Model)
	local radius, flare = 0.33, 0.3
	ring(model, GOLD, 10, radius, 0.09, 0.18, 0.08)
	ring(model, GOLD_DARK, 10, radius - 0.045, 0.09, 0.17, 0.03)
	for i = 1, 5 do
		local base = around(i / 5, radius - 0.035, 0.12, flare)
		local size = Vector3.new(0.07, 0.6, 0.23)
		local right = base * CFrame.new(0.115, 0.3, 0.02) * CFrame.Angles(0, -QUARTER - 0.22, 0)
		local left = base * CFrame.new(-0.115, 0.3, 0.02) * CFrame.Angles(0, QUARTER + 0.22, 0)
		add(model, "WedgePart", GOLD, size, right)
		add(model, "WedgePart", GOLD_PALE, size, left)
		spike(model, GOLD_DARK, base * CFrame.new(0, 0, 0.075), 0.4, 0.52, 0.03)
		spike(model, GOLD_LIT, around((i + 0.5) / 5, radius - 0.01, 0.15, flare), 0.3, 0.3, 0.05)
	end
end

local BUILDERS: { [Shape]: (Model) -> () } = { royal = royal, imperial = imperial, solar = solar }

-- Cette méthode permet de construire une couronne de taille 1 lorsqu'une marque change de forme ; sa PrimaryPart
-- (invisible, ancrée, dessous de la couronne) se déplace seule et emporte le reste.
function BountyCrown.build(shape: Shape): Model
	local model = Instance.new("Model")
	model.Name = "Crown"
	local base = Instance.new("Part")
	base.Name = "Base"
	base.Size = Vector3.one * 0.05
	base.Transparency = 1
	base.Anchored = true
	base.CanCollide = false
	base.CanQuery = false
	base.CanTouch = false
	base.CastShadow = false
	base.CFrame = CFrame.identity
	base.Parent = model
	model.PrimaryPart = base
	BUILDERS[shape](model)
	local volume = add(model, "Part", GOLD, Vector3.new(0.9, 0.6, 0.9), CFrame.new(0, 0.35, 0))
	volume.Name = BountyCrown.VOLUME
	volume.Transparency = 1
	for i = 1, LIGHTS do
		local attachment = Instance.new("Attachment")
		attachment.Position = around(i / LIGHTS, LIGHT_RADIUS, LIGHT_HEIGHT, 0).Position
		attachment.Parent = base
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 205, 110)
		light.Brightness = 0.6
		light.Shadows = false
		light.Parent = attachment
	end
	return model
end

-- Cette méthode permet de mettre une couronne à `width` studs de large, lumières comprises, lorsque sa distance à
-- l'observateur change.
function BountyCrown.fit(model: Model, width: number)
	model:ScaleTo(width)
	local base = model.PrimaryPart
	for _, attachment in if base then base:GetChildren() else {} do
		local light = attachment:FindFirstChildOfClass("PointLight")
		if light then
			light.Range = math.min(width * LIGHT_RANGE, LIGHT_MAX_RANGE)
		end
	end
end

return BountyCrown
