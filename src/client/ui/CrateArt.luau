-- Rendu d'une caisse du catalogue (CrateModel) dans un ViewportFrame : page Shop, missions du jour (#731).
local CrateModel = require(script.Parent.Parent.systems.game.CrateModel)
local UIKit = require(script.Parent.UIKit)

local CrateArt = {}

local CRATE_MARGIN = 1.06 -- marge autour de la caisse cadrée (coins de la boîte projetés), sans la couper

-- Cette méthode permet de rendre une caisse du catalogue dans un ViewportFrame (vue de trois quarts, de haut, comme les
-- caisses de la maquette) lorsqu'une ligne, un grand rendu ou une récompense l'affiche la première fois.
-- `aspect` : largeur / hauteur du cadre, à donner s'il vient d'être posé (sa taille n'est pas encore calculée) ; sinon lue
-- sur `parent`.
function CrateArt.draw(parent: GuiObject, index: number, aspect: number?): ViewportFrame
	local viewport = UIKit.create("ViewportFrame", {
		Name = "Crate",
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(150, 140, 130),
		LightColor = Color3.fromRGB(255, 244, 228),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = parent,
	})
	local model = CrateModel.of(index)
	if not model then
		return viewport
	end
	model.Parent = viewport
	local cf, size = model:GetBoundingBox()
	local center = cf.Position
	-- Trois quarts face, un peu de haut : façade, flanc droit et couvercle visibles
	local direction = Vector3.new(0.55, 0.8, 1).Unit
	local fov = 28
	local ratio = aspect or parent.AbsoluteSize.X / math.max(parent.AbsoluteSize.Y, 1)
	ratio = if ratio > 0 and ratio < 100 then ratio else 1.6
	-- Les huit coins de la boîte, projetés sur les axes de la caméra, donnent la place réelle de la caisse : la sphère
	-- englobante resserrée coupait le bas (coin avant) d'une caisse vue de trois quarts, de haut
	local look = -direction
	local right = look:Cross(Vector3.yAxis).Unit
	local up = right:Cross(look).Unit
	local halfWidth, halfHeight, halfDepth = 0, 0, 0
	for x = -1, 1, 2 do
		for y = -1, 1, 2 do
			for z = -1, 1, 2 do
				local corner = cf:VectorToWorldSpace(Vector3.new(x, y, z) * size / 2)
				halfWidth = math.max(halfWidth, math.abs(corner:Dot(right)))
				halfHeight = math.max(halfHeight, math.abs(corner:Dot(up)))
				halfDepth = math.max(halfDepth, math.abs(corner:Dot(look)))
			end
		end
	end
	local tanHalf = math.tan(math.rad(fov / 2))
	-- Distance au centre : les coins les plus proches de la caméra paraissent plus grands, d'où la demi-profondeur ajoutée
	-- avant de dimensionner (un coin à (d - p) du capteur occupe halfHeight / (d - p))
	local distance = math.max(halfHeight / tanHalf, halfWidth / (tanHalf * ratio)) * CRATE_MARGIN + halfDepth
	local camera = UIKit.create("Camera", {
		FieldOfView = fov,
		CFrame = CFrame.lookAt(center + direction * distance, center),
		Parent = viewport,
	})
	viewport.CurrentCamera = camera
	viewport.LightDirection = Vector3.new(-0.35, -1, -0.45).Unit
	return viewport
end

return CrateArt
