-- Caisse d'armes du shop habillée aux couleurs d'une collection (#332, modèle `ReplicatedStorage.Props.Crate`,
-- tools/shop/crate_model.py) : couleurs et matières des pièces, bande de la collection sur le couvercle, pochoir propre à
-- la caisse (#434, place et taille : CrateStencil). Rendue dans un ViewportFrame par la page Shop et le résultat d'une
-- ouverture (docs/ui.md « Shop (charte Podium) »), depuis que la salle de présentation 3D est retirée.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CrateStencil = require(Shared:WaitForChild("CrateStencil"))
local ShopCatalog = require(Shared:WaitForChild("ShopCatalog"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))

local CrateModel = {}

-- Une MeshPart par matière ; la bande LidStripe prend la couleur de la collection
local CRATE = ReplicatedStorage:WaitForChild("Props"):WaitForChild("Crate") :: Model
local CRATE_PLANKS = { Color3.fromRGB(150, 104, 62), Enum.Material.Wood }
local CRATE_FRAME = { Color3.fromRGB(128, 90, 56), Enum.Material.Wood }
local CRATE_STEEL = { Color3.fromRGB(62, 64, 68), Enum.Material.Metal }
local CRATE_LOOK: { [string]: { any } } = {
	Interior = { Color3.fromRGB(34, 26, 18), Enum.Material.SmoothPlastic },
	BodyPlanks = CRATE_PLANKS,
	LidPlanks = CRATE_PLANKS,
	BodyFrame = CRATE_FRAME,
	LidFrame = CRATE_FRAME,
	BodySteel = CRATE_STEEL,
	LidSteel = CRATE_STEEL,
	Rope = { Color3.fromRGB(176, 156, 116), Enum.Material.Fabric },
	LidStripe = { Color3.fromRGB(226, 58, 40), Enum.Material.SmoothPlastic },
}
-- Pochoir du couvercle (#434) : texte peint par une SurfaceGui sur une pièce invisible « LidStencil » (préfixe Lid :
-- il suit le couvercle) ; hauteur des capitales et encre de l'ancien pochoir modelé
local STENCIL_AT = Vector3.new(table.unpack(CrateStencil.AT)) -- centre, par rapport au pivot de la caisse
local STENCIL_SIZE = Vector3.new(table.unpack(CrateStencil.SIZE))
local STENCIL_INK = Color3.fromRGB(24, 22, 20)
local STENCIL_PIXELS = 200 -- pixels par stud
local STENCIL_TEXT = 52 -- px : capitales d'Oswald à la hauteur de l'ancien pochoir
-- Marque de la monnaie (#730, variante B à comparer, pas retenue) : icône du prix (liasse ou diamant) peinte sur le
-- dessus du couvercle, à droite de la bande, par un Decal (dessiné par un ViewportFrame, contrairement au pochoir).
-- Studio seulement, attribut `DebugCrateMark` = "B" sur workspace avant la première ouverture du shop
local MARK_ATTRIBUTE = "DebugCrateMark"
local MARK_AT = Vector3.new(1.1, 2.015, 0) -- centre, par rapport au pivot ; dessus du couvercle à 2,01
local MARK_SIZE = Vector3.new(1.0, 0.01, 1.0)

-- Cette méthode permet de poser le pochoir (texte de la caisse) sur le couvercle d'une copie du modèle lorsque la caisse
-- est habillée ; sans texte, rien n'est posé.
local function addStencil(model: Model, pivot: CFrame, stencil: string)
	if stencil == "" then
		return
	end
	local plate = Instance.new("Part")
	plate.Name = "LidStencil"
	plate.Transparency = 1
	plate.CastShadow = false
	plate.Anchored = true
	plate.CanCollide = false
	plate.Size = STENCIL_SIZE
	plate.CFrame = pivot * CFrame.new(STENCIL_AT)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back -- +z : face avant de la caisse
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = STENCIL_PIXELS
	gui.LightInfluence = 1
	gui.Parent = plate
	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.FontFace = UITheme.Fonts.Display
	text.TextScaled = true
	local maxSize = Instance.new("UITextSizeConstraint")
	maxSize.MaxTextSize = STENCIL_TEXT
	maxSize.Parent = text
	text.TextColor3 = STENCIL_INK
	text.Text = stencil
	text.Parent = gui
	plate.Parent = model
end

-- Cette méthode permet de poser l'icône de la monnaie du prix sur le dessus du couvercle (variante B, #730) lorsque la
-- caisse est habillée dans Studio avec l'attribut `DebugCrateMark` = "B" sur workspace ; sinon rien n'est posé.
local function addMark(model: Model, pivot: CFrame, currency: string)
	if not (RunService:IsStudio() and workspace:GetAttribute(MARK_ATTRIBUTE) == "B") then
		return
	end
	local plate = Instance.new("Part")
	plate.Name = "LidMark"
	plate.Transparency = 1
	plate.CastShadow = false
	plate.Anchored = true
	plate.CanCollide = false
	plate.Size = MARK_SIZE
	plate.CFrame = pivot * CFrame.new(MARK_AT)
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Top
	decal.Texture = WalletRules.ICONS[currency :: WalletRules.Currency] or ""
	decal.Parent = plate
	plate.Parent = model
end

-- Cette méthode permet de donner une copie de la caisse `index` du catalogue (bande et pochoir de sa collection, pièces
-- ancrées sans collision, pivot du modèle d'origine) lorsque la page Shop ou le résultat d'une ouverture la rendent dans
-- un ViewportFrame ; nil si la caisse est inconnue. Le pochoir (SurfaceGui) n'est pas dessiné par un ViewportFrame.
function CrateModel.of(index: number): Model?
	local def = ShopCatalog.CRATES[index]
	if not def then
		return nil
	end
	local model = CRATE:Clone()
	local pivot = CRATE:GetPivot()
	addStencil(model, pivot, ShopCatalog.stencil(def))
	addMark(model, pivot, ShopCatalog.currencyOf(def))
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			local look = CRATE_LOOK[part.Name]
			if look then
				part.Color, part.Material = look[1], look[2]
			end
			if part.Name == "LidStripe" then
				part.Color = Color3.fromRGB(def.stripe[1], def.stripe[2], def.stripe[3])
			end
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
		end
	end
	return model
end

return CrateModel
