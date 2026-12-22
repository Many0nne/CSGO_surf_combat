-- bounty_crown.luau
-- Couronne du joueur mis à prix (#825), en volume : assemblée en Parts, puis fusionnée par couleur (114 pièces → 5, une
-- mise à l'échelle 15 fois moins chère) et écrite dans assets/rbx/Props/Crown.rbxm. Rien n'est publié : la géométrie des
-- unions est dans le .rbxm. À exécuter DANS Studio (mode Edit : UnionAsync est refusé côté client), pendant que
-- `lune run tools/rbxm/receive.luau Props` tourne ; « Export interrompu : partiel » est normal (seul ce modèle est
-- envoyé, aucun autre n'est supprimé). Cf. docs/assets.md « Couronne de mise à prix ».
-- Modèle à la taille 1 (son plus grand diamètre), dessous à l'origine, mis à l'échelle en jeu (BountyCrown.fit).
local HttpService = game:GetService("HttpService")
local SerializationService = game:GetService("SerializationService")

local BASE = "http://localhost:34990" -- port fixe, cf. tools/rbxm/receive.luau
local PATH = "assets/rbx/Props/Crown.rbxm"
-- Vrai : garde dans ReplicatedStorage.__CrownParts la version en Parts, pour comparer les deux rendus (à supprimer après)
local KEEP_PARTS = false
-- Les unions sont calculées en grand : à la taille 1, les petites pièces (4 centièmes de stud) perdent des faces
local UNION_SCALE = 8

type Look = { name: string, color: Color3, material: Enum.Material }

-- L'or est un plastique lisse éclairé : en Neon, il devient un aplat jaune citron ou orange, sans relief. Sans lumière à
-- elle (LIGHTS), la couronne vire au brun à contre-jour. Seules les perles et les rubis luisent (Neon assombri).
local SMOOTH, NEON = Enum.Material.SmoothPlastic, Enum.Material.Neon
local GOLD: Look = { name = "Gold", color = Color3.fromRGB(255, 170, 20), material = SMOOTH }
local GOLD_LIT: Look = { name = "GoldLit", color = Color3.fromRGB(255, 190, 50), material = SMOOTH }
local GOLD_DARK: Look = { name = "GoldDark", color = Color3.fromRGB(120, 64, 8), material = SMOOTH }
local PEARL: Look = { name = "Pearls", color = Color3.fromRGB(150, 112, 34), material = NEON }
local RUBY: Look = { name = "Rubies", color = Color3.fromRGB(110, 6, 10), material = NEON }

-- Lumières autour de la couronne, qui la font briller : nombre, distance à l'axe et hauteur ; portée posée en jeu
local LIGHTS = 3
local LIGHT_RADIUS, LIGHT_HEIGHT = 0.85, 0.4
local QUARTER = math.pi / 2

-- Cette méthode permet de régler une pièce qui ne touche à rien (ni collision, ni rayon, ni ombre) lorsqu'elle est créée.
local function inert(part: BasePart)
	part.Anchored = false
	part.Massless = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
end

-- Cette méthode permet de souder une pièce à la base du modèle lorsqu'elle y entre.
local function weld(model: Model, part: BasePart)
	local base = model.PrimaryPart :: BasePart
	local joint = Instance.new("Weld")
	joint.Part0 = base
	joint.Part1 = part
	joint.C0 = base.CFrame:ToObjectSpace(part.CFrame)
	joint.Parent = part
	part.Parent = model
end

-- Cette méthode permet d'ajouter une pièce à la couronne en construction lorsqu'une forme en a besoin.
local function add(model: Model, className: string, look: Look, size: Vector3, cframe: CFrame): BasePart
	local part = Instance.new(className :: any) :: BasePart
	inert(part)
	part.Name = look.name
	part.Size = size
	part.CFrame = cframe
	part.Color = look.color
	part.Material = look.material
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	weld(model, part)
	return part
end

-- Cette méthode permet de donner le repère d'un point du tour (-Z vers l'extérieur, évasé de `flare` radians) lorsque
-- des pièces se répartissent en cercle ; `turn` : angle en tours.
local function around(turn: number, radius: number, y: number, flare: number): CFrame
	return CFrame.Angles(0, turn * 2 * math.pi, 0) * CFrame.new(0, y, -radius) * CFrame.Angles(-flare, 0, 0)
end

-- Cette méthode permet d'ajouter un anneau à 16 pans lorsque le bandeau ou un bourrelet est construit.
local function ring(model: Model, look: Look, radius: number, y: number, height: number, depth: number)
	local width = 2 * (radius + depth / 2) * math.tan(math.pi / 16)
	for i = 1, 16 do
		add(model, "Part", look, Vector3.new(width, height, depth), around(i / 16, radius, y, 0))
	end
end

-- Cette méthode permet d'ajouter une pointe (triangle en deux coins) lorsque le haut est construit ; `at` : milieu de sa
-- base, -Z vers l'extérieur.
local function spike(model: Model, look: Look, at: CFrame, width: number, height: number, depth: number)
	local size = Vector3.new(depth, height, width / 2)
	add(model, "WedgePart", look, size, at * CFrame.new(width / 4, height / 2, 0) * CFrame.Angles(0, -QUARTER, 0))
	add(model, "WedgePart", look, size, at * CFrame.new(-width / 4, height / 2, 0) * CFrame.Angles(0, QUARTER, 0))
end

-- Cette méthode permet de construire la couronne en Parts lorsqu'on la génère : bandeau à bourrelets, huit pointes
-- évasées à perles, rubis sur le bandeau ; plus la base ancrée (invisible) et le volume où naissent les éclats.
local function buildParts(): Model
	local model = Instance.new("Model")
	model.Name = "Crown"
	local base = Instance.new("Part")
	inert(base)
	base.Name = "Base"
	base.Size = Vector3.one * 0.05
	base.Transparency = 1
	base.Anchored = true
	base.CFrame = CFrame.identity
	base.Parent = model
	model.PrimaryPart = base

	local radius, flare = 0.37, 0.2
	-- Doublure un peu plus épaisse que les bourrelets : à fleur, les deux faces scintillaient, vues de dessous
	ring(model, GOLD_DARK, radius - 0.025, 0.13, 0.2, 0.06)
	ring(model, GOLD_LIT, radius, 0.035, 0.07, 0.09)
	ring(model, GOLD, radius, 0.13, 0.13, 0.06)
	ring(model, GOLD_LIT, radius, 0.215, 0.05, 0.08)
	for i = 1, 8 do
		local foot = around(i / 8, radius, 0.22, flare)
		spike(model, GOLD, foot, 0.3, 0.36, 0.05)
		-- Doublure sombre : l'intérieur de la couronne se distingue de l'avant, la forme se lit creuse
		spike(model, GOLD_DARK, foot * CFrame.new(0, 0, 0.035), 0.27, 0.32, 0.03)
		local pearl = add(model, "Part", PEARL, Vector3.one * 0.1, CFrame.new((foot * CFrame.new(0, 0.39, 0)).Position));
		(pearl :: Part).Shape = Enum.PartType.Ball
		local gem = around(i / 8, radius + 0.03, 0.125, 0) * CFrame.Angles(0, 0, math.pi / 4)
		add(model, "Part", RUBY, Vector3.new(0.075, 0.075, 0.04), gem)
	end

	local volume = add(model, "Part", GOLD, Vector3.new(0.9, 0.6, 0.9), CFrame.new(0, 0.35, 0))
	volume.Name = "Volume"
	volume.Transparency = 1
	for i = 1, LIGHTS do
		local attachment = Instance.new("Attachment")
		attachment.Name = "Light" .. i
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

-- Cette méthode permet de fusionner les pièces visibles d'une même matière en une seule union lorsque la couronne est
-- construite ; le modèle doit être dans le DataModel.
local function fuse(model: Model)
	local groups: { [string]: { BasePart } } = {}
	for _, look in { GOLD, GOLD_LIT, GOLD_DARK, PEARL, RUBY } do
		groups[look.name] = {}
	end
	for _, part in model:GetChildren() do
		local group = groups[part.Name]
		if group and part:IsA("BasePart") then
			table.insert(group, part)
		end
	end
	for name, group in groups do
		local first = table.remove(group, 1) :: BasePart
		local union = first:UnionAsync(group, Enum.CollisionFidelity.Box, Enum.RenderFidelity.Precise)
		inert(union)
		union.Name = name
		union.Color = first.Color
		union.Material = first.Material
		union.UsePartColor = true
		for _, part in group do
			part:Destroy()
		end
		first:Destroy()
		weld(model, union)
	end
end

-- Cette méthode permet d'encoder un buffer en hexadécimal lorsqu'il doit transiter dans un corps HTTP texte.
local function toHex(b: buffer): string
	local parts = table.create(buffer.len(b))
	for i = 0, buffer.len(b) - 1 do
		parts[i + 1] = string.format("%02x", buffer.readu8(b, i))
	end
	return table.concat(parts)
end

if KEEP_PARTS then
	local parts = buildParts()
	parts.Name = "__CrownParts"
	parts.Parent = game:GetService("ReplicatedStorage")
end
local model = buildParts()
model:ScaleTo(UNION_SCALE)
model.Parent = workspace
local ok, err = pcall(function()
	fuse(model)
	model:ScaleTo(1)
	model.Parent = nil
	local bytes = SerializationService:SerializeInstancesAsync({ model })
	HttpService:PostAsync(
		BASE .. "/rbxm?path=" .. HttpService:UrlEncode(PATH),
		toHex(bytes),
		Enum.HttpContentType.TextPlain
	)
end)
HttpService:PostAsync(BASE .. "/done", if ok then "partiel" else tostring(err), Enum.HttpContentType.TextPlain)
local pieces = #model:GetChildren()
model:Destroy()
return if ok then "Crown.rbxm envoyé, " .. pieces .. " pièces" else "échec : " .. tostring(err)
