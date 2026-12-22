-- Vol de billets vers le solde (#616, #753, repris par les missions du jour #731) : à une récompense, des liasses partent
-- de l'élément cliqué en arc jusqu'à l'icône des dollars de la barre du menu, l'une après l'autre.
local TweenService = game:GetService("TweenService")

local UIKit = require(script.Parent.UIKit)

local DollarFlight = {}

-- Nombre de liasses, décalage entre deux départs (s), durée d'un vol (s), hauteur de l'arc et taille (px de maquette 1080p)
local COUNT = 8
local STAGGER = 0.06
local TIME = 0.55
local ARC = 90
local SIZE = 42
local SPREAD = 60 -- écart latéral au hasard de l'arc : les liasses ne se superposent pas
local Z_INDEX = 20

-- Cette méthode permet de convertir le centre d'un élément en position dans la racine mise à l'échelle lorsqu'une liasse
-- part ou arrive (AbsolutePosition est en px d'écran, la racine en px de maquette).
local function centerIn(root: Frame, item: GuiObject): Vector2
	local scale = root:GetAttribute("Scale")
	local s = if type(scale) == "number" and scale > 0 then scale else 1
	return (item.AbsolutePosition + item.AbsoluteSize / 2 - root.AbsolutePosition) / s
end

-- Cette méthode permet de faire voler une liasse de `from` à `to` sur un arc après `delay` s ; `onArrive` est appelé à
-- l'arrivée, la liasse disparaît.
local function fly(root: Frame, from: Vector2, to: Vector2, delay: number, onArrive: () -> ())
	local bill = UIKit.dollarIcon(root, SIZE, {
		Name = "FlyingDollar",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(from.X, from.Y),
		Visible = false,
		ZIndex = Z_INDEX,
	})
	for _, child in bill:GetChildren() do
		if child:IsA("ImageLabel") then
			child.ZIndex += Z_INDEX
		end
	end
	local control = (from + to) / 2 + Vector2.new((math.random() - 0.5) * SPREAD, -ARC)
	local progress = Instance.new("NumberValue")
	progress.Changed:Connect(function(t: number)
		local p = from:Lerp(control, t):Lerp(control:Lerp(to, t), t)
		bill.Position = UDim2.fromOffset(p.X, p.Y)
	end)
	task.delay(delay, function()
		bill.Visible = true
		local info = TweenInfo.new(TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local tween = TweenService:Create(progress, info, { Value = 1 })
		tween.Completed:Connect(function()
			bill:Destroy()
			progress:Destroy()
			onArrive()
		end)
		tween:Play()
	end)
end

-- Cette méthode permet de lancer les liasses de `from` jusqu'à `to` (éléments de l'interface) dans `root` lorsqu'une
-- récompense est donnée ; `onArrive` reçoit le rang de chaque liasse arrivée.
function DollarFlight.launch(root: Frame, from: GuiObject, to: GuiObject, onArrive: (rank: number) -> ())
	local start, stop = centerIn(root, from), centerIn(root, to)
	local arrived = 0
	for i = 1, COUNT do
		fly(root, start, stop, (i - 1) * STAGGER, function()
			arrived += 1
			onArrive(arrived)
		end)
	end
end

return DollarFlight
