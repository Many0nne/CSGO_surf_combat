-- Décor des menus refaits (#772, docs/ui/refonte/SPEC.md section 4) : une image de rampes grise plein écran
-- (assets/scene.png de la refonte), teintée par ImageColor3 à la couleur de la rareté du skin regardé (RarityTints,
-- InventoryScreenRules.tint ; transition Motion.Tint), avec le voile vertical des pages vitrine (Inventaire, Shop) ou le
-- voile uniforme à 0,62 des pages à lire (Réglages, Infos, Apprendre, Feedback). Préchargée avec le menu : l'écran de
-- chargement attend MenuDecor.isReady. Un seul décor pour tout le menu (MainMenu) : il ne bouge pas quand la page
-- change (#772, étape 3). Sur Jouer, le personnage passe devant : l'image est alors posée dans la scène 3D
-- (MenuScene, fond derrière le personnage), qui suit la même teinte (`onTint`), et l'image d'interface s'efface.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local AssetPreload = require(script.Parent.Parent.systems.game.AssetPreload)
local UIKit = require(script.Parent.UIKit)
local UIKitRules = require(script.Parent.UIKitRules)

local C = UITheme.Colors

local MenuDecor = {}

-- Image publiée du décor (docs/ui/refonte/assets/scene.png, 1600 x 900, en gris)
MenuDecor.IMAGE = "rbxassetid://78255567370244"
-- Voile des pages vitrine : opacité du Veil selon la hauteur dans le bloc de 720 px (SPEC section 4)
-- stylua: ignore
MenuDecor.SHOWCASE_VEIL = {
	{ y = 0,   opacity = 0.45 },
	{ y = 90,  opacity = 0 },
	{ y = 270, opacity = 0 },
	{ y = 440, opacity = 0.62 },
	{ y = 720, opacity = 0.82 },
}

-- Voile uniforme des pages à lire (SPEC section 4) : Veil à 0,62 d'opacité
MenuDecor.READING_VEIL = 0.62

-- Voile posé sur l'image : vitrine (dégradé vertical) ou lecture (uniforme) ; nil : aucun (Jouer)
export type VeilKind = "showcase" | "reading"

export type Decor = {
	Instance: Frame,
	setTint: (color: Color3, instant: boolean?) -> (),
	getTint: () -> Color3,
	onTint: (listener: (color: Color3, instant: boolean) -> ()) -> (),
	setImageVisible: (visible: boolean) -> (),
	setVeil: (kind: VeilKind?, instant: boolean?) -> (),
	place: (layout: UIKitRules.MenuLayout) -> (),
}

local ready = false
local preloading = false

-- Cette méthode permet de charger l'image du décor en tâche de fond lorsque le menu se construit ; le décor est prêt
-- une fois l'image chargée ou son chargement échoué (rien n'attend indéfiniment).
local function preload()
	if preloading then
		return
	end
	preloading = true
	task.spawn(function()
		AssetPreload.images({ MenuDecor.IMAGE })
		ready = true
	end)
end

-- Cette méthode permet de savoir si l'image du décor est chargée lorsque l'écran de chargement du lancement décide de se
-- lever.
function MenuDecor.isReady(): boolean
	return ready
end

-- Cette méthode permet de construire le décor plein écran (image teintée puis voile vitrine) dans `parent` lorsqu'une
-- page du menu refaite s'initialise ; le voile se cale ensuite sur le bloc de la page (`place`).
function MenuDecor.build(parent: Instance): Decor
	preload()
	local root = UIKit.frame({
		Name = "MenuDecor",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Parent = parent,
	})
	local image = UIKit.create("ImageLabel", {
		Name = "Scene",
		Image = MenuDecor.IMAGE,
		ScaleType = Enum.ScaleType.Crop,
		ImageColor3 = C.NeutralTint,
		BackgroundColor3 = C.Night,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Parent = root,
	})
	local steps = MenuDecor.SHOWCASE_VEIL
	local height = steps[#steps].y
	-- Au-dessus et au-dessous du bloc (fenêtre plus haute que lui) : le voile garde sa valeur de bord
	local above = UIKit.frame({
		Name = "VeilAbove",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 1 - steps[1].opacity,
		Size = UDim2.fromScale(1, 0),
		Parent = root,
	})
	local below = UIKit.frame({
		Name = "VeilBelow",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 1 - steps[#steps].opacity,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0),
		Parent = root,
	})
	local veil = UIKit.frame({
		Name = "Veil",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 0,
		Size = UDim2.fromScale(1, 1),
		Parent = root,
	})
	local keypoints = {}
	for _, step in steps do
		table.insert(keypoints, NumberSequenceKeypoint.new(step.y / height, 1 - step.opacity))
	end
	UIKit.create("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new(keypoints),
		Parent = veil,
	})
	-- Voile uniforme des pages à lire (Réglages, Infos, Apprendre, Feedback), plein écran
	local reading = UIKit.frame({
		Name = "ReadingVeil",
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = 1 - MenuDecor.READING_VEIL,
		Size = UDim2.fromScale(1, 1),
		Parent = root,
	})
	-- Transparences de chaque voile montré : vitrine (Inventaire, Shop) ou lecture ; un voile s'efface ailleurs
	local veilRest: { [VeilKind]: { [Frame]: number } } = {
		showcase = {
			[veil] = veil.BackgroundTransparency,
			[above] = above.BackgroundTransparency,
			[below] = below.BackgroundTransparency,
		},
		reading = { [reading] = reading.BackgroundTransparency },
	}
	local tint = C.NeutralTint
	local listeners: { (Color3, boolean) -> () } = {}
	return {
		Instance = root,
		setTint = function(color: Color3, instant: boolean?)
			tint = color
			if instant then
				image.ImageColor3 = color
			else
				UIKit.tween(image, UITheme.Motion.Tint, { ImageColor3 = color })
			end
			for _, listener in listeners do
				listener(color, instant == true)
			end
		end,
		getTint = function()
			return tint
		end,
		onTint = function(listener: (Color3, boolean) -> ())
			table.insert(listeners, listener)
			listener(tint, true)
		end,
		setImageVisible = function(visible: boolean)
			image.ImageTransparency = if visible then 0 else 1
			image.BackgroundTransparency = if visible then 0 else 1
		end,
		setVeil = function(kind: VeilKind?, instant: boolean?)
			for veilKind, frames in veilRest do
				local shown = veilKind == kind
				for frame, rest in frames do
					local goal = if shown then rest else 1
					if instant then
						frame.BackgroundTransparency = goal
					elseif frame.BackgroundTransparency ~= goal then
						UIKit.tween(frame, if shown then UITheme.Motion.Enter else UITheme.Motion.Exit, {
							BackgroundTransparency = goal,
						})
					end
				end
			end
		end,
		place = function(layout: UIKitRules.MenuLayout)
			local top = layout.y
			local span = height * layout.scale
			veil.Position = UDim2.fromOffset(0, top)
			veil.Size = UDim2.new(1, 0, 0, span)
			above.Size = UDim2.new(1, 0, 0, math.max(0, top))
			below.Size = UDim2.new(1, 0, 0, math.max(0, layout.canvasHeight - top - span))
		end,
	}
end

return MenuDecor
