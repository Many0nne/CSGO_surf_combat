--!nocheck
-- Essai de cartes d'acier sans publier (#695, R2, R3 : matière de la M9, R6 : teinte neutralisée et biseau fin) : à coller dans la barre de commande de Studio, en mode Edit
-- (EditableImage refusé en playtest). Peint la lame (couleur, rugosité, métal) et la couleur de la soie (noire hors de
-- l'anneau), puis les pose sur le modèle `workspace.KarambitR2` (copie du viewmodel posée devant la caméra).
-- Pièges (docs/assets.md) : budget mémoire des EditableImage, relancer en réécrivant les images de `_G.KMaps`.
-- PROFILE = BLADE_PROFILE de build_karambit.py (t, hauteur, limite du biseau ; pouces), relu par un dump.
local PROFILE = {{0.0000,1.2209,0.0340},{0.0156,1.2057,0.2585},{0.0312,1.1907,0.3454},{0.0469,1.1754,0.3979},{0.0625,1.1597,0.4297},{0.0781,1.1433,0.4460},{0.0938,1.1272,0.4499},{0.1094,1.1110,0.4444},{0.1250,1.0946,0.4378},{0.1406,1.0779,0.4312},{0.1562,1.0610,0.4244},{0.1719,1.0430,0.4172},{0.1875,1.0235,0.4094},{0.2031,1.0051,0.4020},{0.2188,0.9889,0.3956},{0.2344,0.9741,0.3896},{0.2500,0.9593,0.3837},{0.2656,0.9439,0.3776},{0.2812,0.9279,0.3712},{0.2969,0.9113,0.3645},{0.3125,0.8938,0.3575},{0.3281,0.8756,0.3502},{0.3438,0.8567,0.3427},{0.3594,0.8377,0.3351},{0.3750,0.8188,0.3275},{0.3906,0.8004,0.3202},{0.4062,0.7824,0.3130},{0.4219,0.7646,0.3058},{0.4375,0.7468,0.2987},{0.4531,0.7287,0.2915},{0.4688,0.7096,0.2838},{0.4844,0.6890,0.2756},{0.5000,0.6670,0.2668},{0.5156,0.6444,0.2577},{0.5312,0.6217,0.2487},{0.5469,0.5995,0.2398},{0.5625,0.5782,0.2313},{0.5781,0.5581,0.2233},{0.5938,0.5394,0.2158},{0.6094,0.5217,0.2087},{0.6250,0.5047,0.2019},{0.6406,0.4874,0.1950},{0.6562,0.4692,0.1877},{0.6719,0.4498,0.1799},{0.6875,0.4294,0.1718},{0.7031,0.4080,0.1632},{0.7188,0.3858,0.1543},{0.7344,0.3629,0.1452},{0.7500,0.3398,0.1359},{0.7656,0.3169,0.1268},{0.7812,0.2944,0.1178},{0.7969,0.2727,0.1091},{0.8125,0.2518,0.1007},{0.8281,0.2313,0.0925},{0.8438,0.2110,0.0844},{0.8594,0.1906,0.0763},{0.8750,0.1700,0.0680},{0.8906,0.1487,0.0595},{0.9062,0.1260,0.0504},{0.9219,0.1020,0.0408},{0.9375,0.0779,0.0312},{0.9531,0.0559,0.0223},{0.9688,0.0358,0.0143},{0.9844,0.0176,0.0075},{1.0000,0.0000,0.0000}}
local H_MAX, FUV = 1.25, { -3.6, -0.75, 4.8 } -- hauteur max de la bande de lame ; repère UV plan de la soie (y0, z0, taille)
local RING_C, RING_KEEP = Vector2.new(-2.625, 0.145), 0.72 -- centre et rayon gardé en acier autour de l'anneau
local TINT = { 1.07, 1.07, 0.845 } -- R6 : neutralise l'ambiance violette du jeu (mesuré en plein jour : saturation 0,21 -> 0,04)

local N = 256
local AS = game:GetService("AssetService")

-- Cette méthode permet de lire la hauteur de la lame et la limite du biseau à la position t le long de la lame.
local function hprof(t)
	for i = 1, #PROFILE - 1 do
		local a, b = PROFILE[i], PROFILE[i + 1]
		if t <= b[1] then
			local f = (t - a[1]) / math.max(b[1] - a[1], 1e-6)
			return a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f
		end
	end
	return 0, 0
end

-- Cette méthode permet de tirer un bruit pseudo-aléatoire stable pour une cellule (x, y).
local function hash(x, y)
	local s = math.sin(x * 127.1 + y * 311.7) * 43758.5453
	return s - math.floor(s)
end

-- Cette méthode permet d'interpoler en douceur entre deux bornes.
local function smooth(e0, e1, x)
	local t = math.clamp((x - e0) / (e1 - e0), 0, 1)
	return t * t * (3 - 2 * t)
end

-- Cette méthode permet de peindre la lame avec la matière de la M9 (R3) lorsqu'on lit un texel (u le long, v en
-- hauteur) : plat revêtu sombre (0,19, métal 0, rugosité 0,40), seul le biseau du tranchant en acier brossé clair
-- (0,53, métal 1, rugosité 0,32), comme la réf. au repos (5:33).
local function blade(u, v)
	local hv = (v % 0.5) / 0.5
	local hgt = hv * H_MAX
	local h = hprof(u)
	local bev = math.min(0.08, 0.2 * h) -- R6 : filet clair étroit le long du tranchant, comme la réf. au repos
	local brushed = 0.05 * (hash(math.floor(u * 220), math.floor(hv * 40)) - 0.5) + 0.03 * (hash(math.floor(u * 60), 7) - 0.5)
	local k = 1 - smooth(bev * 0.8, bev * 1.15, hgt) -- 1 dans le biseau, 0 sur le plat
	local steel = 0.53 + brushed + 0.08 * (1 - smooth(0, 0.035, hgt))
	local coat = 0.19 + 0.014 * (hash(math.floor(u * 300), math.floor(hv * 120)) - 0.5)
	return steel * k + coat * (1 - k), 0.32 * k + 0.40 * (1 - k), k, true
end

-- Cette méthode permet de peindre la soie : noire sous le manche, même revêtement sombre que la lame sur l'anneau.
local function frame(u, v)
	local uu = (u % 0.5) * 2
	local y, z = FUV[1] + uu * FUV[3], FUV[2] + v * FUV[3]
	local d = (Vector2.new(y, z) - RING_C).Magnitude
	if d > RING_KEEP then
		return 0.055 + 0.01 * hash(math.floor(u * 200), math.floor(v * 200)), 0.7, 0, true
	end
	return 0.19 + 0.014 * (hash(math.floor(u * 300), math.floor(v * 300)) - 0.5), 0.40, 0, true
end

-- Cette méthode permet d'écrire une carte peinte dans des EditableImage (1 = couleur, 2 = rugosité, 3 = métal),
-- ligne par ligne avec une pause toutes les 8 lignes pour ne pas figer Studio.
local function bake(fn, targets)
	local bufs = {}
	for k in targets do
		bufs[k] = buffer.create(N * N * 4)
	end
	for y = 0, N - 1 do
		local v = 1 - (y + 0.5) / N
		for x = 0, N - 1 do
			local c, r, m, black = fn((x + 0.5) / N, v)
			local t = black and { 1, 1, 1 } or TINT
			local i = (y * N + x) * 4
			local vals = { { c * t[1], c * t[2], c * t[3] }, { r, r, r }, { m, m, m } }
			for k, b in bufs do
				local q = vals[k]
				buffer.writeu8(b, i, q[1] * 255)
				buffer.writeu8(b, i + 1, q[2] * 255)
				buffer.writeu8(b, i + 2, q[3] * 255)
				buffer.writeu8(b, i + 3, 255)
			end
		end
		if y % 8 == 0 then
			task.wait()
		end
	end
	for k, b in bufs do
		targets[k]:WritePixelsBuffer(Vector2.zero, Vector2.new(N, N), b)
	end
end

-- Cette méthode permet de créer les images une seule fois (budget mémoire), puis de les repeindre et de les poser.
local function newImage()
	return AS:CreateEditableImage({ Size = Vector2.new(N, N) })
end
_G.KMaps = _G.KMaps
	or { Blade = { newImage(), newImage(), newImage() }, Frame = { newImage() } }
task.spawn(function()
	bake(blade, _G.KMaps.Blade)
	bake(frame, _G.KMaps.Frame)
	local vm = workspace:FindFirstChild("KarambitR2")
	if vm then
		for name, imgs in _G.KMaps do
			local sa = vm:FindFirstChild(name, true):FindFirstChildOfClass("SurfaceAppearance")
			sa.ColorMapContent = Content.fromObject(imgs[1])
			if imgs[2] then
				sa.RoughnessMapContent = Content.fromObject(imgs[2])
				sa.MetalnessMapContent = Content.fromObject(imgs[3])
			end
		end
	end
	print("[paint_metal] fini")
end)
