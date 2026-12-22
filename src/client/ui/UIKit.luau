-- Briques communes des écrans : création d'Instances, texte au thème, tweens, icônes en Frames,
-- mise à l'échelle selon la résolution. Les valeurs de style viennent toutes de UITheme.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local ContentProvider = game:GetService("ContentProvider")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local WalletRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WalletRules"))
local WeaponProfile = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WeaponProfile"))
local WeaponSkins = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WeaponSkins"))
local CharacterAppearance = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CharacterAppearance"))
local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local HUDRules = require(script.Parent.HUDRules)
local PodiumRules = require(script.Parent.PodiumRules)
local PodiumGlyphRules = require(script.Parent.PodiumGlyphRules)
local PodiumGlyphs: PodiumGlyphRules.Font = require(script.Parent.PodiumGlyphs) :: any
local EffectClock = require(script.Parent.Parent.systems.game.EffectClock)

local C = UITheme.Colors
local Motion = UITheme.Motion

local UIKit = {}

-- Propriétés texte traduites à la création (#518) : un texte français non vide y suit la langue (Locale.apply)
local LOCALIZED_PROPS = { Text = true, PlaceholderText = true }

-- Cette méthode permet de créer une Instance avec ses propriétés et ses enfants lorsqu'un écran se construit.
-- Les textes (`Text`, `PlaceholderText`) sont donnés en français, avec leurs paramètres dans `TextArgs` (#518) : ils
-- sont traduits et suivent les changements de langue. Ne jamais y passer un texte déjà traduit par Locale.t.
function UIKit.create(className: string, props: { [string]: any }?, children: { Instance }?): any
	local inst = Instance.new(className)
	local parent = nil
	if props then
		local args = props.TextArgs
		for key, value in props do
			if key == "Parent" or key == "TextArgs" then
				if key == "Parent" then
					parent = value
				end
			elseif LOCALIZED_PROPS[key] and type(value) == "string" and value ~= "" then
				Locale.apply(inst, value, args, key)
			else
				(inst :: any)[key] = value
			end
		end
	end
	if children then
		for _, child in children do
			child.Parent = inst
		end
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

-- Cette méthode permet de créer un cadre sans bordure lorsqu'on a besoin d'un fond ou d'un conteneur.
function UIKit.frame(props: { [string]: any }): Frame
	local defaults = { BorderSizePixel = 0, BackgroundColor3 = C.Panel }
	for key, value in props do
		defaults[key] = value
	end
	return UIKit.create("Frame", defaults)
end

-- Cette méthode permet de créer un texte au thème (fond transparent, police et couleur par défaut) lorsqu'un libellé est posé.
function UIKit.text(props: { [string]: any }): TextLabel
	local defaults = {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		FontFace = UITheme.Fonts.Body,
		TextColor3 = C.Text,
		TextSize = UITheme.TextSize.Body,
		TextXAlignment = Enum.TextXAlignment.Left,
	}
	for key, value in props do
		defaults[key] = value
	end
	return UIKit.create("TextLabel", defaults)
end

-- Cette méthode permet de poser un texte doublé d'une ombre noire décalée lorsque le titrage du HUD ou du menu est
-- construit ; renvoie le texte puis son ombre, à mettre à jour ensemble.
function UIKit.shadowedText(parent: GuiObject, props: { [string]: any }, offset: number): (TextLabel, TextLabel)
	local shadowProps = table.clone(props)
	shadowProps.Name = (props.Name or "Text") .. "Shadow"
	shadowProps.TextColor3 = C.Black
	shadowProps.TextTransparency = 0.35
	shadowProps.Position = (props.Position or UDim2.new()) + UDim2.fromOffset(offset, offset)
	shadowProps.Parent = parent
	local shadow = UIKit.text(shadowProps)
	props.Parent = parent
	return UIKit.text(props), shadow
end

-- Icône du tir à la tête (#365) : tête de profil percée à la tempe, blanche, teinte par ImageColor3.
-- assets/ui/hud/tete_headshot.png (tools/ui/make_headshot_icon.py, Decal 84172163666417 ; ci-dessous l'id de l'image)
UIKit.HEADSHOT_IMAGE = "rbxassetid://137640274134996"

-- Cette méthode permet de poser l'icône du tir à la tête (ambre, doublée d'une ombre noire décalée) lorsqu'une ligne du
-- kill feed ou l'écran de mort signale un kill à la tête ; renvoie son cadre, à la taille de l'icône.
function UIKit.headshotIcon(parent: GuiObject, size: number, shadowOffset: number, props: { [string]: any }?): Frame
	local holder = UIKit.frame({
		Name = "Headshot",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(size, size),
	})
	if props then
		for key, value in props do
			(holder :: any)[key] = value
		end
	end
	for _, shadow in { true, false } do
		UIKit.create("ImageLabel", {
			Name = if shadow then "IconShadow" else "Icon",
			Image = UIKit.HEADSHOT_IMAGE,
			ImageColor3 = if shadow then C.Black else C.Accent,
			ImageTransparency = if shadow then 0.35 else 0,
			BackgroundTransparency = 1,
			Position = if shadow then UDim2.fromOffset(shadowOffset, shadowOffset) else UDim2.new(),
			Size = UDim2.fromScale(1, 1),
			ZIndex = if shadow then 1 else 2,
			Parent = holder,
		})
	end
	holder.Parent = parent
	return holder
end

-- Cette méthode permet de poser une icône de monnaie en couleur (doublée d'une ombre noire décalée si `shadowOffset` > 0)
-- lorsqu'un solde, un gain ou un prix est affiché ; renvoie son cadre carré, de côté `size`.
local function walletIcon(
	name: string,
	image: string,
	parent: Instance,
	size: number,
	shadowOffset: number,
	props: { [string]: any }?
): Frame
	local holder = UIKit.frame({
		Name = name,
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(size, size),
	})
	if props then
		for key, value in props do
			(holder :: any)[key] = value
		end
	end
	for _, shadow in { true, false } do
		if shadow and shadowOffset <= 0 then
			continue
		end
		UIKit.create("ImageLabel", {
			Name = if shadow then "IconShadow" else "Icon",
			Image = image,
			ImageColor3 = if shadow then C.Black else C.White,
			ImageTransparency = if shadow then 0.35 else 0,
			BackgroundTransparency = 1,
			Position = if shadow then UDim2.fromOffset(shadowOffset, shadowOffset) else UDim2.new(),
			Size = UDim2.fromScale(1, 1),
			ScaleType = Enum.ScaleType.Fit,
			ZIndex = if shadow then 1 else 2,
			Parent = holder,
		})
	end
	holder.Parent = parent
	return holder
end

-- Cette méthode permet de poser l'icône des dollars (#752 : liasse de billets verte, ombre noire décalée de 2 px) après
-- un solde ou un gain en dollars lorsqu'il est affiché ; `size` = côté de l'icône, renvoie son cadre.
function UIKit.dollarIcon(parent: Instance, size: number, props: { [string]: any }?): Frame
	return walletIcon("Dollar", WalletRules.DOLLAR_ICON, parent, size, 2, props)
end

-- Cette méthode permet de poser l'icône des gemmes (#755 : diamant bleu, ombre noire décalée de 2 px) après un solde ou
-- un prix en gemmes lorsqu'il est affiché ; `size` = côté de l'icône, renvoie son cadre.
function UIKit.gemIcon(parent: Instance, size: number, props: { [string]: any }?): Frame
	return walletIcon("Gem", WalletRules.GEM_ICON, parent, size, 2, props)
end

-- Cette méthode permet de poser l'icône de la monnaie d'un prix (ombre noire décalée de `shadowOffset` px) lorsqu'un
-- prix ou un montant est affiché ; renvoie son cadre, que `setCurrencyIcon` peut repeindre.
function UIKit.currencyIcon(
	currency: WalletRules.Currency,
	parent: Instance,
	size: number,
	shadowOffset: number,
	props: { [string]: any }?
): Frame
	local name = if currency == WalletRules.GEMS then "Gem" else "Dollar"
	return walletIcon(name, WalletRules.ICONS[currency], parent, size, shadowOffset, props)
end

-- Cette méthode permet de repeindre une icône de monnaie posée par `currencyIcon` lorsque la monnaie du prix change
-- (la vue détail passe d'une caisse en dollars à une caisse en gemmes).
function UIKit.setCurrencyIcon(holder: Instance, currency: WalletRules.Currency)
	holder.Name = if currency == WalletRules.GEMS then "Gem" else "Dollar"
	for _, child in holder:GetChildren() do
		if child:IsA("ImageLabel") then
			child.Image = WalletRules.ICONS[currency]
		end
	end
end

-- Taille des libellés ambrés du menu (#280) : à 13 px avec contour noir, l'utilisateur les trouvait illisibles
local ACCENT_LABEL_SIZE = 16

-- Cette méthode permet de poser un libellé ambré du menu (Oswald gras 16 px, ombre noire décalée, sans contour) lorsque
-- un titre de section ou un nom de stat est construit ; renvoie le texte puis son ombre.
function UIKit.accentLabel(parent: GuiObject, props: { [string]: any }): (TextLabel, TextLabel)
	local merged: { [string]: any } = {
		FontFace = UITheme.Fonts.Display,
		TextSize = ACCENT_LABEL_SIZE,
		TextColor3 = C.Accent,
		ZIndex = 2,
	}
	for key, value in props do
		merged[key] = value
	end
	-- Ombre de 1 px : à 2 px, les lettres paraissaient doublées une fois l'écran réduit (fenêtre de 607 px de haut)
	return UIKit.shadowedText(parent, merged, 1)
end

-- Cette méthode permet de poser une étiquette en boîte (texte court sur fond plein, largeur selon le texte) lorsqu'une
-- ligne précise un état ou nomme une touche ; se range dans un UIListLayout par `order`.
function UIKit.tag(parent: GuiObject, name: string, order: number, background: Color3, color: Color3): TextLabel
	local label = UIKit.text({
		Name = name,
		FontFace = UITheme.Fonts.Display,
		TextSize = UITheme.TextSize.Min,
		TextColor3 = color,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = background,
		BackgroundTransparency = 0,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 24),
		LayoutOrder = order,
		Parent = parent,
	})
	UIKit.padding(label, 0, 8, 0, 8)
	return label
end

-- Cette méthode permet de poser une ligne horizontale d'aides (alignée à gauche, centrée en hauteur) lorsqu'un écran
-- rappelle ses touches en bas à gauche ; à remplir avec UIKit.keyHint.
function UIKit.hintRow(parent: GuiObject, props: { [string]: any }): Frame
	local merged: { [string]: any } = {
		Name = "Hints",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 24),
		Parent = parent,
	}
	for key, value in props do
		merged[key] = value
	end
	local row = UIKit.frame(merged)
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
		Parent = row,
	})
	return row
end

-- Cette méthode permet d'ajouter à une ligne d'aides une touche en boîte os suivie de son action lorsqu'un menu nomme
-- une touche (#308 : même écriture partout) ; `key` nil : texte seul, atténué (remarque en fin de ligne).
function UIKit.keyHint(row: GuiObject, order: number, key: string?, action: string)
	if key then
		Locale.apply(UIKit.tag(row, "Key" .. order, 2 * order - 1, C.Bone, C.Ground), key)
	end
	local label = UIKit.text({
		Name = "Action" .. order,
		FontFace = UITheme.Fonts.DisplayMedium,
		TextSize = UITheme.TextSize.Min,
		TextColor3 = if key then C.TextSoft else C.Muted,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 24),
		LayoutOrder = 2 * order,
		Parent = row,
	})
	Locale.bind(label, function()
		return Locale.t(action) .. "      "
	end)
end

-- Cette méthode permet de dessiner la silhouette plate d'une arme, de profil, à partir des MeshParts de son viewmodel
-- (bras exclus) lorsqu'une icône d'arme est créée (barre d'armes, équipement) ; la teinte vient de ImageColor3.
-- `textured` (#308) : l'arme garde ses textures et ses couleurs, éclairée, pour un grand rendu plutôt qu'une icône ;
-- habillée du skin `skinId` (#268, nil : d'origine). `mirrored` (Inventaire Podium) : vue de l'autre face, pointe à
-- gauche, comme les rendus de la maquette. `lie` (cartes et emplacements de l'Inventaire) : une arme plus haute que
-- longue (Karambit debout dans WeaponProfile) est couchée d'un quart de tour à l'image, pour être cadrée comme les
-- autres armes, à une taille comparable.
function UIKit.weaponSilhouette(
	parent: GuiObject,
	viewmodelName: string,
	aspect: number,
	textured: boolean?,
	skinId: string?,
	mirrored: boolean?,
	lie: boolean?
): ViewportFrame
	local fov = 15
	local viewport = UIKit.create("ViewportFrame", {
		Name = "Silhouette",
		BackgroundTransparency = 1,
		Ambient = if textured then Color3.fromRGB(170, 170, 170) else C.White,
		LightColor = if textured then C.White else C.Black,
		Size = UDim2.fromScale(1, 1),
		Parent = parent,
	})
	local viewModels = ReplicatedStorage:FindFirstChild("ViewModels")
	local source = viewModels and viewModels:FindFirstChild(viewmodelName)
	if not source then
		return viewport
	end
	local model = Instance.new("Model")
	for _, part in source:GetChildren() do
		if part:IsA("MeshPart") and part.Transparency < 1 then
			local copy = part:Clone()
			if textured then
				for _, child in copy:GetChildren() do
					if not child:IsA("SurfaceAppearance") then
						child:Destroy()
					end
				end
			else
				copy:ClearAllChildren()
				copy.TextureID = ""
				copy.Color = C.White
				copy.Material = Enum.Material.SmoothPlastic
			end
			copy.Anchored = true
			copy.Parent = model
		end
	end
	if textured and skinId then
		WeaponSkins.apply(model, viewmodelName, skinId)
	end
	model.Parent = viewport
	if #model:GetChildren() == 0 then
		return viewport
	end
	-- Vue de profil, pointe à droite, même face que l'aperçu du shop (WeaponProfile, #429) : caméra sur le +Z du profil
	local profile, _, extents = WeaponProfile.of(model, viewmodelName)
	local width, height = extents.X, extents.Y
	local roll = 0
	-- Arme dont l'autre flanc est nu (MIASMA, #802) : sa face reste montrée, pointe à droite ou image tournée
	local mirrorMode = if mirrored then WeaponProfile.mirrorOf(viewmodelName) else "back"
	if mirrorMode ~= "back" then
		mirrored = false
		roll = if mirrorMode == "roll" then 180 else 0
	end
	if lie and height > width then
		-- Quart de tour de la caméra autour de sa visée : l'image tourne d'autant, la hauteur devient la longueur
		width, height = height, width
		roll += if mirrored then -90 else 90
	end
	local halfHeight = math.max(width / 2 / aspect, height / 2) * 1.08
	local distance = halfHeight / math.tan(math.rad(fov / 2)) + extents.Z
	local camera = UIKit.create("Camera", { FieldOfView = fov, Parent = viewport })
	camera.CFrame = if mirrored
		then profile * CFrame.Angles(0, math.pi, 0) * CFrame.new(0, 0, distance)
		else profile * CFrame.new(0, 0, distance)
	if mirrored then
		-- Lumière du côté de la caméra, un peu plongeante : la lumière par défaut éclairait l'autre face
		viewport.LightDirection = (camera.CFrame.LookVector - camera.CFrame.UpVector * 0.6).Unit
	end
	camera.CFrame *= CFrame.Angles(0, 0, math.rad(roll))
	viewport.CurrentCamera = camera
	return viewport
end

-- Cette méthode permet de créer le portrait d'un personnage habillé d'une tenue (#521, nil : d'origine), buste de trois
-- quarts, lorsqu'une carte de l'écran d'équipement ou du shop montre une tenue ; `aspect` : largeur / hauteur du cadre.
function UIKit.outfitPortrait(parent: GuiObject, outfitId: string?, aspect: number): ViewportFrame
	local fov = 20
	local viewport = UIKit.create("ViewportFrame", {
		Name = "Portrait",
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(150, 150, 160),
		LightColor = C.White,
		LightDirection = Vector3.new(-0.6, -0.8, -1),
		Size = UDim2.fromScale(1, 1),
		Parent = parent,
	})
	local template = CharacterAppearance.getTemplate()
	if not template then
		return viewport
	end
	local wasArchivable = template.Archivable
	template.Archivable = true
	local model = template:Clone()
	template.Archivable = wasArchivable
	for _, item in model:GetDescendants() do
		if item:IsA("LuaSourceContainer") then
			item:Destroy()
		elseif item:IsA("BasePart") then
			item.Anchored = true
		end
	end
	CharacterAppearance.apply(model, outfitId)
	model:PivotTo(CFrame.new())
	model.Parent = viewport
	-- Buste (haut du torse et tête) vu de trois quarts face : l'avant du rig est -Z
	local head = model:FindFirstChild("Head")
	local focus = if head and head:IsA("BasePart") then head.Position - Vector3.new(0, 1.2, 0) else Vector3.zero
	local halfHeight = 2.4
	local distance = halfHeight / math.tan(math.rad(fov / 2))
	local direction = Vector3.new(0.45, 0.15, -1).Unit
	local camera = UIKit.create("Camera", { FieldOfView = fov, Parent = viewport })
	camera.CFrame = CFrame.lookAt(focus + direction * distance * math.max(1, 1 / aspect), focus)
	viewport.CurrentCamera = camera
	return viewport
end

-- Cette méthode permet de créer un bouton texte sans effet natif lorsqu'un écran gère lui-même survol et clic.
function UIKit.button(props: { [string]: any }): TextButton
	local defaults = {
		AutoButtonColor = false,
		BorderSizePixel = 0,
		FontFace = UITheme.Fonts.Display,
		TextColor3 = C.Text,
		TextSize = UITheme.TextSize.Small,
		BackgroundColor3 = C.Panel,
	}
	for key, value in props do
		defaults[key] = value
	end
	return UIKit.create("TextButton", defaults)
end

-- Cette méthode permet d'ajouter une bordure uniforme lorsqu'un panneau ou un bouton doit être cerné.
function UIKit.stroke(parent: GuiObject, color: Color3, thickness: number?): UIStroke
	return UIKit.create("UIStroke", {
		Color = color,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = parent,
	})
end

-- Cette méthode permet d'ajouter des marges internes lorsqu'un conteneur doit décoller son contenu des bords.
function UIKit.padding(parent: GuiObject, top: number, right: number, bottom: number, left: number): UIPadding
	return UIKit.create("UIPadding", {
		PaddingTop = UDim.new(0, top),
		PaddingRight = UDim.new(0, right),
		PaddingBottom = UDim.new(0, bottom),
		PaddingLeft = UDim.new(0, left),
		Parent = parent,
	})
end

-- Cette méthode permet de lancer une interpolation et de la renvoyer lorsqu'un élément doit s'animer.
function UIKit.tween(inst: Instance, info: TweenInfo, goals: { [string]: any }): Tween
	-- Rejeu filmé au ralenti (#586) : interpolations du HUD à la vitesse du rejeu
	local tween = TweenService:Create(inst, EffectClock.tweenInfo(info), goals)
	tween:Play()
	return tween
end

-- Cette méthode permet de tracer un segment (Frame tournée) entre deux points lorsqu'une icône est dessinée sans image.
function UIKit.line(parent: GuiObject, x1: number, y1: number, x2: number, y2: number, thickness: number, color: Color3)
	local dx, dy = x2 - x1, y2 - y1
	local len = math.sqrt(dx * dx + dy * dy)
	return UIKit.frame({
		Name = "Line",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset((x1 + x2) / 2, (y1 + y2) / 2),
		Size = UDim2.fromOffset(len + thickness, thickness),
		Rotation = math.deg(math.atan2(dy, dx)),
		BackgroundColor3 = color,
		Parent = parent,
	})
end

-- Cette méthode permet de créer un conteneur d'icône transparent lorsqu'une icône en segments est construite.
local function iconBox(parent: GuiObject, size: Vector2, name: string): Frame
	return UIKit.frame({
		Name = name,
		Size = UDim2.fromOffset(size.X, size.Y),
		BackgroundTransparency = 1,
		Parent = parent,
	})
end

-- Cette méthode permet de dessiner une croix de fermeture lorsqu'un bouton « fermer » est créé.
function UIKit.crossIcon(parent: GuiObject, color: Color3): Frame
	local box = iconBox(parent, Vector2.new(14, 14), "CrossIcon")
	UIKit.line(box, 2, 2, 12, 12, 2, color)
	UIKit.line(box, 12, 2, 2, 12, 2, color)
	return box
end

-- Cette méthode permet de dessiner une flèche vers la droite lorsqu'un bouton d'action en affiche une.
function UIKit.arrowIcon(parent: GuiObject, color: Color3): Frame
	local box = iconBox(parent, Vector2.new(22, 16), "ArrowIcon")
	UIKit.line(box, 1, 8, 18, 8, 3, color)
	UIKit.line(box, 12, 2, 18, 8, 3, color)
	UIKit.line(box, 12, 14, 18, 8, 3, color)
	return box
end

export type MouseIconKind = "wheelUp" | "wheelDown" | "wheelClick"

-- Icône de souris (#254) : corps de 14x20 px (trait compris) centré dans une boîte de 20x34, chevron de 4 px au-dessus
-- (molette vers le haut) ou en dessous (vers le bas), dans le sens du geste
local MOUSE_ICON_SIZE = Vector2.new(20, 34)
local MOUSE_BODY = Vector2.new(14, 20)
local MOUSE_STROKE = 2
UIKit.MouseIconSize = MOUSE_ICON_SIZE
UIKit.MouseBodyHeight = MOUSE_BODY.Y

-- Cette méthode permet de dessiner une souris (contour, molette pleine) avec un chevron au-dessus ou en dessous lorsqu'un
-- geste de molette remplace son libellé (Réglages > TOUCHES) ; sans chevron : clic molette.
function UIKit.mouseIcon(parent: GuiObject, kind: MouseIconKind, color: Color3, transparency: number?): Frame
	local alpha = transparency or 0
	local box = iconBox(parent, MOUSE_ICON_SIZE, "MouseIcon")
	box:SetAttribute("Kind", kind)
	local cx = MOUSE_ICON_SIZE.X / 2
	local bodyTop = (MOUSE_ICON_SIZE.Y - MOUSE_BODY.Y) / 2
	-- Corps : le trait (UIStroke) est posé à l'extérieur du cadre, d'où le retrait de MOUSE_STROKE de chaque côté
	local body = UIKit.frame({
		Name = "Body",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(cx, bodyTop + MOUSE_STROKE),
		Size = UDim2.fromOffset(MOUSE_BODY.X - 2 * MOUSE_STROKE, MOUSE_BODY.Y - 2 * MOUSE_STROKE),
		BackgroundTransparency = 1,
		Parent = box,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(0, 7), Parent = body })
	UIKit.create("UIStroke", { Color = color, Thickness = MOUSE_STROKE, Transparency = alpha, Parent = body })
	local wheel = UIKit.frame({
		Name = "Wheel",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(cx, bodyTop + 4),
		Size = UDim2.fromOffset(4, 7),
		BackgroundColor3 = color,
		BackgroundTransparency = alpha,
		Parent = box,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = wheel })
	if kind ~= "wheelClick" then
		-- Chevron de 8 px de large et 4 px de haut, à 2 px du corps
		local up = kind == "wheelUp"
		local tipY = if up then 1 else MOUSE_ICON_SIZE.Y - 1
		local baseY = if up then 5 else MOUSE_ICON_SIZE.Y - 5
		for _, side in { -4, 4 } do
			local line = UIKit.line(box, cx + side, baseY, cx, tipY, 2, color)
			line.BackgroundTransparency = alpha
		end
	end
	return box
end

-- Cette méthode permet de dessiner l'emblème du jeu (deux rampes en Λ) lorsque le logo est affiché.
function UIKit.emblem(parent: GuiObject): Frame
	local box = iconBox(parent, Vector2.new(30, 30), "Emblem")
	UIKit.line(box, 3, 24, 15, 6, 2.5, C.Accent)
	UIKit.line(box, 15, 6, 27, 24, 2.5, C.Accent)
	UIKit.line(box, 3, 24, 27, 24, 2.5, C.Accent)
	UIKit.line(box, 8, 24, 15, 13, 2.5, C.Text)
	UIKit.line(box, 15, 13, 22, 24, 2.5, C.Text)
	return box
end

-- Échelle du HUD (#250, facteur 0,5 à 1) et rappels des éléments qui la suivent
local hudFactor = 1
local hudScaleListeners: { (number) -> () } = {}
-- HUD masqué jusqu'à ce que son échelle sauvegardée soit appliquée (#282) et cadres à afficher alors
local hudShown = false
local hiddenUntilShown: { GuiObject } = {}
-- Attributs d'un texte du HUD sous plancher (#282) : taille voulue par l'élément, échelle de son cadre
local TEXT_BASE_ATTR = "HudTextBase"
local TEXT_SCALE_ATTR = "HudTextScale"
-- Textes dont les changements de taille directs sont suivis (clés faibles : pas de fuite à leur destruction)
local watchedTexts: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet d'afficher les éléments de bord du HUD lorsque son échelle sauvegardée est appliquée, ou que son
-- délai d'attente est passé (init.client) : avant, ils restent masqués pour ne pas paraître à 100 % puis sauter.
function UIKit.showHud()
	if hudShown then
		return
	end
	hudShown = true
	for _, frame in hiddenUntilShown do
		frame.Visible = true
	end
	hiddenUntilShown = {}
end

-- Cette méthode permet de masquer un cadre du HUD lorsqu'il est construit avant que son échelle soit connue ; il
-- s'affiche à UIKit.showHud.
function UIKit.hideUntilHudShown(frame: GuiObject)
	if hudShown then
		return
	end
	frame.Visible = false
	table.insert(hiddenUntilShown, frame)
end

-- Cette méthode permet de savoir si une instance est un texte dont la taille compte lorsqu'un plancher s'applique.
local function isText(inst: Instance): boolean
	return inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox")
end

-- Cette méthode permet de poser la taille d'un texte du HUD lorsque son cadre est à l'échelle `scale` : la première
-- taille lue devient sa base, relevée au plancher de HUDRules si elle ferait moins à l'écran.
local function floorText(label: TextLabel, scale: number)
	if label.TextScaled then
		return
	end
	local base = label:GetAttribute(TEXT_BASE_ATTR)
	if type(base) ~= "number" then
		base = label.TextSize
		label:SetAttribute(TEXT_BASE_ATTR, base)
	end
	label:SetAttribute(TEXT_SCALE_ATTR, scale)
	label.TextSize = HUDRules.flooredTextSize(base :: number, scale)
	if not watchedTexts[label] then
		watchedTexts[label] = true
		-- Taille écrite directement par un élément (autre que la nôtre) : elle devient la base, plancher réappliqué
		label:GetPropertyChangedSignal("TextSize"):Connect(function()
			local current = label:GetAttribute(TEXT_SCALE_ATTR)
			local known = label:GetAttribute(TEXT_BASE_ATTR)
			if type(current) ~= "number" or type(known) ~= "number" then
				return
			end
			if label.TextSize ~= HUDRules.flooredTextSize(known, current) then
				label:SetAttribute(TEXT_BASE_ATTR, label.TextSize)
				label.TextSize = HUDRules.flooredTextSize(label.TextSize, current)
			end
		end)
	end
end

-- Cette méthode permet de garder les textes d'un cadre du HUD lisibles (#282) lorsqu'il est réduit : chaque texte, présent
-- ou ajouté plus tard, ne descend pas sous le plancher à l'écran. Renvoie la fonction à rappeler quand `getScale` change.
function UIKit.floorHudText(container: Instance, getScale: () -> number): () -> ()
	-- Cette méthode permet de reposer tous les textes du cadre lorsque son échelle change.
	local function apply()
		local scale = getScale()
		for _, inst in container:GetDescendants() do
			if isText(inst) then
				floorText(inst :: TextLabel, scale)
			end
		end
	end
	container.DescendantAdded:Connect(function(inst)
		if isText(inst) then
			floorText(inst :: TextLabel, getScale())
		end
	end)
	apply()
	return apply
end

-- Cette méthode permet de changer en direct la taille d'un texte du HUD lorsqu'un élément la fait varier (arme en main,
-- libellé de touche) : la taille demandée devient la base, et le plancher de son cadre reste appliqué.
function UIKit.setHudTextSize(label: TextLabel, size: number)
	label:SetAttribute(TEXT_BASE_ATTR, size)
	local scale = label:GetAttribute(TEXT_SCALE_ATTR)
	label.TextSize = if type(scale) == "number" then HUDRules.flooredTextSize(size, scale) else size
end

-- Cette méthode permet de changer l'échelle des éléments de bord du HUD lorsque le réglage change : chaque racine
-- `edge` et chaque UIScale branché par onHudScale se met à jour en direct.
function UIKit.setHudScale(factor: number)
	if factor == hudFactor then
		return
	end
	hudFactor = factor
	for _, listener in hudScaleListeners do
		listener(factor)
	end
end

-- Cette méthode permet de suivre l'échelle du HUD lorsqu'un élément s'y adapte : le rappel est appelé tout de suite
-- avec le facteur courant, puis à chaque changement, jusqu'à la destruction de `owner` (pas de rappel orphelin).
function UIKit.onHudScale(owner: Instance, listener: (number) -> ())
	table.insert(hudScaleListeners, listener)
	owner.Destroying:Once(function()
		local index = table.find(hudScaleListeners, listener)
		if index then
			table.remove(hudScaleListeners, index)
		end
	end)
	listener(hudFactor)
end

-- Cette méthode permet de créer le cadre racine d'un ScreenGui mis à l'échelle de la résolution lorsque l'écran est construit :
-- les maquettes sont en 720 px de haut, le contenu est agrandi ou réduit en gardant le cadre plein écran. `edge` : racine
-- d'éléments de bord du HUD, qui suit en plus l'échelle du HUD (#250) ; l'attribut Scale vaut alors l'échelle totale.
-- `podium` (HUD en charte Podium, #792) : cotes de la maquette 1080p, échelle min(largeur / 1920, hauteur / 1080)
-- (PodiumRules.scale) au lieu de la hauteur / 720.
function UIKit.scaledRoot(gui: ScreenGui, edge: boolean?, podium: boolean?): Frame
	local root = UIKit.frame({ Name = "Root", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = gui })
	local scale = UIKit.create("UIScale", { Parent = root })
	local floorTexts: (() -> ())? = nil
	local function update()
		local camera = workspace.CurrentCamera
		local height = camera and camera.ViewportSize.Y or UITheme.Layout.ReferenceHeight
		local s = math.clamp(height / UITheme.Layout.ReferenceHeight, 0.75, 1.6)
		if podium then
			local artboard = UITheme.Podium
			local view = if camera then camera.ViewportSize else Vector2.new(artboard.Width, artboard.Height)
			s = PodiumRules.scale(view.X, view.Y)
		end
		if edge then
			s *= hudFactor
		end
		scale.Scale = s
		root.Size = UDim2.fromScale(1 / s, 1 / s)
		root:SetAttribute("Scale", s)
		if floorTexts then
			floorTexts()
		end
	end
	update()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
	end
	if edge then
		-- #282 : textes au plancher à l'échelle totale, et racine masquée tant que l'échelle sauvegardée n'est pas connue
		floorTexts = UIKit.floorHudText(root, function()
			return scale.Scale
		end)
		UIKit.hideUntilHudShown(root)
		UIKit.onHudScale(root, update)
	end
	return root
end

-- Fond sombre du HUD (assets/ui/hud/scrim_coin.png, Decal 139288849836344) : blanc, opaque en bas à gauche, effacé vers
-- le haut et la droite. Les autres coins s'obtiennent par rotation (un ImageRectSize négatif ne retourne pas l'image).
local SCRIM_IMAGE = "rbxassetid://128710099398466"
-- Variante bord (#247, assets/ui/hud/scrim_bord.png, Decal 76113717632250 ; ci-dessous l'id de l'image du Decal) :
-- opaque au milieu du bord bas, effacée vers le haut et les côtés. Une seule image : deux coins collés en miroir
-- laissaient un filet clair à leur jonction.
local SCRIM_EDGE_IMAGE = "rbxassetid://104671552818880"
local SCRIM_ROTATION = { BottomLeft = 0, TopLeft = 90, TopRight = 180, BottomRight = -90, Bottom = 0, Top = 180 }

-- Cette méthode permet de poser un fond sombre sans bord, opaque dans un coin (ou au milieu d'un bord, `Top` / `Bottom`) et
-- effacé vers les côtés opposés, lorsqu'un élément du HUD est posé sur la scène ; `size` est la taille vue (largeur totale
-- pour un bord).
function UIKit.cornerScrim(
	parent: GuiObject,
	corner: "BottomLeft" | "TopLeft" | "TopRight" | "BottomRight" | "Bottom" | "Top",
	size: Vector2,
	transparency: number
): ImageLabel
	local edge = corner == "Top" or corner == "Bottom"
	local right = corner == "TopRight" or corner == "BottomRight"
	local top = corner == "TopLeft" or corner == "TopRight" or corner == "Top"
	local originX = if edge then 0.5 elseif right then 1 else 0
	local origin = UDim2.fromScale(originX, top and 0 or 1)
	local offsetX = if edge then 0 elseif right then -size.X / 2 else size.X / 2
	local rotation = SCRIM_ROTATION[corner]
	local quarter = rotation % 180 ~= 0
	return UIKit.create("ImageLabel", {
		Name = "Scrim" .. corner,
		Image = if edge then SCRIM_EDGE_IMAGE else SCRIM_IMAGE,
		ImageColor3 = C.Scrim,
		ImageTransparency = transparency,
		BackgroundTransparency = 1,
		Rotation = rotation,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = origin + UDim2.fromOffset(offsetX, top and size.Y / 2 or -size.Y / 2),
		Size = quarter and UDim2.fromOffset(size.Y, size.X) or UDim2.fromOffset(size.X, size.Y),
		Parent = parent,
	})
end

-- Propriété de transparence à animer selon la classe (pas de CanvasGroup : sa texture devient floue à basse qualité).
local FADE_PROPS = {
	Frame = { "BackgroundTransparency" },
	TextLabel = { "BackgroundTransparency", "TextTransparency", "TextStrokeTransparency" },
	TextButton = { "BackgroundTransparency", "TextTransparency", "TextStrokeTransparency" },
	ImageLabel = { "BackgroundTransparency", "ImageTransparency" },
	ImageButton = { "BackgroundTransparency", "ImageTransparency" },
	UIStroke = { "Transparency" },
}

-- Reliquats de transparence d'un fondu en cours, par racine : un second fondu lancé en plein vol repart des vraies valeurs.
local activeFades: { [Instance]: { [Instance]: { [string]: number } } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de faire apparaître une arborescence d'éléments en jouant la transparence de chacun lorsqu'un
-- groupe doit apparaître sans CanvasGroup ; `delay` retarde le début.
function UIKit.fadeIn(root: Instance, info: TweenInfo, delay: number?)
	local rest = activeFades[root]
	if not rest then
		rest = {}
		for _, inst in root:GetDescendants() do
			local props = FADE_PROPS[inst.ClassName]
			-- Les lettres d'un gros titre en image (#803) suivent la transparence de leur texte, déjà animée
			if props and not inst:GetAttribute("PodiumGlyph") then
				local values = {}
				for _, prop in props do
					values[prop] = (inst :: any)[prop]
				end
				rest[inst] = values
			end
		end
		activeFades[root] = rest
	end
	for inst, values in rest do
		for prop in values do
			(inst :: any)[prop] = 1
		end
	end
	task.delay(delay or 0, function()
		for inst, values in rest do
			if inst.Parent then
				UIKit.tween(inst, info, values)
			end
		end
		task.delay(info.Time, function()
			if activeFades[root] == rest then
				activeFades[root] = nil
			end
		end)
	end)
end

-- Cette méthode permet de faire apparaître un cadre en fondu avec un léger glissement lorsqu'un écran entre ;
-- `dy` est le décalage vertical de départ (px), `delay` le retard avant l'animation.
function UIKit.reveal(group: GuiObject, delay: number?, dy: number?)
	local target = group:GetAttribute("RestPosition") or group.Position
	group:SetAttribute("RestPosition", target)
	group.Position = target + UDim2.fromOffset(0, dy or 14)
	UIKit.fadeIn(group, Motion.Enter, delay)
	task.delay(delay or 0, function()
		UIKit.tween(group, Motion.Enter, { Position = target })
	end)
end

-- Cette méthode permet d'ajouter un léger enfoncement au clic lorsqu'un bouton doit réagir à la pression.
function UIKit.pressFeedback(button: GuiButton)
	local scale = UIKit.create("UIScale", { Parent = button })
	button.MouseButton1Down:Connect(function()
		UIKit.tween(scale, Motion.Press, { Scale = 0.97 })
	end)
	button.MouseButton1Up:Connect(function()
		UIKit.tween(scale, Motion.Hover, { Scale = 1 })
	end)
	button.MouseLeave:Connect(function()
		UIKit.tween(scale, Motion.Hover, { Scale = 1 })
	end)
end

-- Cette méthode permet de relier survol et sortie de souris à deux jeux de propriétés lorsqu'un élément change d'aspect au survol.
function UIKit.hover(button: GuiButton, target: Instance, normal: { [string]: any }, hovered: { [string]: any })
	button.MouseEnter:Connect(function()
		UIKit.tween(target, Motion.Hover, hovered)
	end)
	button.MouseLeave:Connect(function()
		UIKit.tween(target, Motion.Hover, normal)
	end)
end

-- Cette méthode permet de créer un bouton secondaire cerné (ANNULER, CLOSE) lorsqu'une modale propose une action neutre.
function UIKit.ghostButton(parent: GuiObject, label: string, size: UDim2): TextButton
	local btn = UIKit.button({
		Text = label,
		Size = size,
		BackgroundColor3 = C.Panel,
		TextSize = UITheme.TextSize.Small,
		Parent = parent,
	})
	local stroke = UIKit.stroke(btn, C.BorderStrong)
	UIKit.hover(btn, stroke, { Color = C.BorderStrong }, { Color = C.Accent })
	UIKit.hover(btn, btn, { BackgroundColor3 = C.Panel }, { BackgroundColor3 = C.Raised })
	UIKit.pressFeedback(btn)
	return btn
end

-- Cette méthode permet de créer un bouton principal ambre lorsqu'une modale propose l'action à valider.
function UIKit.accentButton(parent: GuiObject, label: string, size: UDim2): TextButton
	local btn = UIKit.button({
		Text = label,
		Size = size,
		BackgroundColor3 = C.Accent,
		TextColor3 = C.Ground,
		TextSize = UITheme.TextSize.Small,
		Parent = parent,
	})
	btn.MouseEnter:Connect(function()
		if btn.Active then
			UIKit.tween(btn, Motion.Hover, { BackgroundColor3 = C.AccentHover })
		end
	end)
	btn.MouseLeave:Connect(function()
		if btn.Active then
			UIKit.tween(btn, Motion.Hover, { BackgroundColor3 = C.Accent })
		end
	end)
	UIKit.pressFeedback(btn)
	return btn
end

-- Cette méthode permet d'afficher un bouton ambre comme actif ou désactivé lorsqu'une condition d'envoi change.
function UIKit.setAccentEnabled(btn: TextButton, enabled: boolean)
	btn.Active = enabled
	UIKit.tween(btn, Motion.Color, {
		BackgroundColor3 = enabled and C.Accent or C.AccentMuted,
		TextColor3 = enabled and C.Ground or C.Muted,
	})
end

-- Cette méthode permet de créer un bouton carré « fermer » avec sa croix lorsqu'un panneau peut être fermé.
function UIKit.closeButton(parent: GuiObject): TextButton
	local btn = UIKit.button({
		Name = "Close",
		Text = "",
		Size = UDim2.fromOffset(44, 44),
		BackgroundTransparency = 1,
		Parent = parent,
	})
	local stroke = UIKit.stroke(btn, C.BorderStrong)
	local icon = UIKit.crossIcon(btn, C.Text)
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	UIKit.hover(btn, stroke, { Color = C.BorderStrong }, { Color = C.Accent })
	for _, line in icon:GetChildren() do
		UIKit.hover(btn, line, { BackgroundColor3 = C.Text }, { BackgroundColor3 = C.Accent })
	end
	UIKit.pressFeedback(btn)
	return btn
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Charte « Podium » (docs/ui.md) : racine à l'échelle 1920 x 1080, textes en px de la maquette, éléments inclinés de
-- 12° (rectangle tourné dans un cadre qui le découpe en haut et en bas), losanges de rareté, coin coupé, grand bloc.
-- ---------------------------------------------------------------------------------------------------------------------

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts
local COS_SKEW = math.cos(math.rad(P.Skew))
local CSS_ATTR = "PodiumCss" -- taille de la maquette d'un texte Podium (px CSS)
local KIND_ATTR = "PodiumKind" -- famille du texte : « display » (Oswald) ou « body » (Roboto Condensed)
local GLYPH_ATTR = "PodiumGlyph" -- lettre d'un gros titre en image (#803) : suit son texte, pas les fondus
-- Attribut de workspace (debug, captures avant/après) : vrai, tous les gros titres reviennent au texte natif agrandi
local NATIVE_TITLES_ATTR = "DebugNativeTitles"
-- Rectangle tourné du grand bloc : assez large et haut pour couvrir un écran 32:9 et un 4:3 une fois tourné
local SLAB_RECT = Vector2.new(3600, 6000)
-- Fond plein écran : pied loin à gauche, assez large pour couvrir un 32:9 de bord à bord et le haut d'un 4:3
local SLAB_FULL_RECT = Vector2.new(6000, 6000)
-- Icônes de monnaie Podium (#802) : liasse de billets d'avant la refonte (#752, 36 px, validée par l'utilisateur) pour les
-- dollars, losange bleu de la maquette (carré de 16 px tourné de 45°) pour les gemmes
local CURRENCY_DOLLAR_SIZE = 36
local CURRENCY_GEM_SIZE = 16
local CURRENCY_GEM_BOX = CURRENCY_GEM_SIZE * math.sqrt(2)

-- Cette méthode permet d'afficher dans une icône de monnaie Podium la liasse (dollars) ou le losange (gemmes) lorsque
-- l'icône est posée ou que la monnaie du prix change ; le cadre prend la taille de la forme montrée.
function UIKit.setPodiumCurrency(holder: Frame, currency: string)
	local gem = currency == WalletRules.GEMS
	holder.Size = if gem
		then UDim2.fromOffset(CURRENCY_GEM_BOX, CURRENCY_GEM_BOX)
		else UDim2.fromOffset(CURRENCY_DOLLAR_SIZE, CURRENCY_DOLLAR_SIZE)
	local shape = holder:FindFirstChild("Shape") :: GuiObject?
	local dollar = holder:FindFirstChild("Dollar") :: GuiObject?
	if shape then
		shape.Visible = gem
	end
	if dollar then
		dollar.Visible = not gem
	end
end

-- Cette méthode permet de poser l'icône d'une monnaie dans un écran Podium (solde, prix, gain) lorsqu'il se construit :
-- liasse en couleur pour les dollars, losange pour les gemmes (`gemColor`, défaut bleu des gemmes, se repeint par
-- `setPodiumCurrencyColor`). Renvoie le cadre, à passer à `setPodiumCurrency` si la monnaie change.
function UIKit.podiumCurrency(parent: Instance, currency: string, props: { [string]: any }?, gemColor: Color3?): Frame
	local holder = UIKit.frame({ Name = "Currency", BackgroundTransparency = 1 })
	local zIndex = 1
	if props then
		for key, value in props do
			(holder :: any)[key] = value
		end
		zIndex = props.ZIndex or zIndex
	end
	UIKit.frame({
		Name = "Shape",
		BackgroundColor3 = gemColor or PC.Gems,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(CURRENCY_GEM_SIZE, CURRENCY_GEM_SIZE),
		Rotation = 45,
		ZIndex = zIndex,
		Parent = holder,
	})
	local dollar = walletIcon("Dollar", WalletRules.DOLLAR_ICON, holder, CURRENCY_DOLLAR_SIZE, 2, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		ZIndex = zIndex,
	})
	for _, image in dollar:GetChildren() do
		if image:IsA("ImageLabel") then
			image.ZIndex += zIndex - 1
		end
	end
	UIKit.setPodiumCurrency(holder, currency)
	holder.Parent = parent
	return holder
end

-- Cette méthode permet de repeindre une icône de monnaie Podium lorsqu'un bouton qui la porte change d'état : losange
-- des gemmes à la couleur du libellé (encre sur jaune, gris atténué), liasse des dollars en couleur, à demi effacée
-- si `dimmed`.
function UIKit.setPodiumCurrencyColor(holder: Frame, color: Color3, dimmed: boolean?)
	local shape = holder:FindFirstChild("Shape") :: Frame?
	if shape then
		shape.BackgroundColor3 = color
	end
	local dollar = holder:FindFirstChild("Dollar")
	if dollar then
		for _, image in dollar:GetChildren() do
			if image:IsA("ImageLabel") then
				local base = if image.Name == "IconShadow" then 0.35 else 0
				image.ImageTransparency = if dimmed then 1 - (1 - base) * 0.4 else base
			end
		end
	end
end
local SLAB_FULL_LEFT = -2000
local SLAB_WORDS = 3 -- le mot géant est répété trois fois

export type PodiumSlab = {
	frame: Frame,
	setColor: (color: Color3) -> (),
	setWord: (word: string) -> (),
}

-- Cette méthode permet de poser la taille d'un texte Podium à l'échelle de sa racine lorsque l'échelle change ou que
-- le texte arrive : plancher appliqué aux petits textes (PodiumRules.flooredCss), rien pour les textes agrandis.
local function applyPodiumText(label: TextLabel, scale: number)
	local css = label:GetAttribute(CSS_ATTR)
	local kind = label:GetAttribute(KIND_ATTR)
	if type(css) ~= "number" or label:FindFirstChild("PodiumGrow") then
		return
	end
	label.TextSize = (PodiumRules.textSize(css, if kind == "display" then "display" else "body", scale))
end

-- Cette méthode permet de créer la racine d'un ScreenGui Podium lorsque l'écran est construit : une seule UIScale,
-- min(largeur / 1920, hauteur / 1080), cadre toujours plein écran (les blocs s'ancrent à leurs bords) ; l'attribut
-- Scale vaut l'échelle. Les textes posés par `UIKit.podiumText` y suivent le plancher des petits écrans.
function UIKit.podiumRoot(gui: ScreenGui): Frame
	local root =
		UIKit.frame({ Name = "PodiumRoot", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = gui })
	local scale = UIKit.create("UIScale", { Parent = root })
	local function update()
		local camera = workspace.CurrentCamera
		local view = if camera then camera.ViewportSize else Vector2.new(P.Width, P.Height)
		local s = PodiumRules.scale(view.X, view.Y)
		scale.Scale = s
		root.Size = UDim2.fromScale(1 / s, 1 / s)
		root:SetAttribute("Scale", s)
		for _, inst in root:GetDescendants() do
			if isText(inst) then
				applyPodiumText(inst :: TextLabel, s)
			end
		end
	end
	root.DescendantAdded:Connect(function(inst)
		if isText(inst) then
			local s = root:GetAttribute("Scale")
			applyPodiumText(inst :: TextLabel, if type(s) == "number" then s else 1)
		end
	end)
	update()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
	end
	return root
end

-- Cette méthode permet de poser un texte Podium lorsqu'un écran se construit : `css` = taille de la maquette (px à 1080p),
-- `kind` = « display » (Oswald, défaut Oswald 700) ou « body » (Roboto Condensed, défaut 400). Au-delà du plafond de
-- TextSize, une UIScale agrandit le texte : sa taille (`Size`) doit alors être en Offset seulement. `className` :
-- « TextButton » ou « TextBox » au lieu d'un TextLabel (valeur éditable, touche cliquable).
function UIKit.podiumText(props: { [string]: any }): TextLabel
	local css: number = props.css
	local kind = props.kind or "body"
	local parent = props.Parent
	local className = props.className or "TextLabel"
	local textProps = table.clone(props)
	textProps.css = nil
	textProps.kind = nil
	textProps.className = nil
	textProps.Parent = nil
	textProps.FontFace = textProps.FontFace or (if kind == "display" then PF.Display else PF.Body)
	textProps.TextColor3 = textProps.TextColor3 or PC.Text
	local size, grow = PodiumRules.textSize(css, kind, 1)
	textProps.TextSize = size
	local boxSize = textProps.Size
	if grow > 1 and typeof(boxSize) == "UDim2" then
		textProps.Size = UDim2.fromOffset(boxSize.X.Offset / grow, boxSize.Y.Offset / grow)
	end
	local label: TextLabel
	if className == "TextLabel" then
		label = UIKit.text(textProps)
	else
		textProps.BackgroundTransparency = textProps.BackgroundTransparency or 1
		textProps.BorderSizePixel = 0
		textProps.TextXAlignment = textProps.TextXAlignment or Enum.TextXAlignment.Left
		textProps.AutoButtonColor = if className == "TextButton" then false else nil
		label = UIKit.create(className, textProps)
	end
	label:SetAttribute(CSS_ATTR, css)
	label:SetAttribute(KIND_ATTR, kind)
	if grow > 1 then
		UIKit.create("UIScale", { Name = "PodiumGrow", Scale = grow, Parent = label })
	end
	label.Parent = parent
	return label
end

-- Cette méthode permet de dire si la police d'un titre est celle de la planche (Oswald 700 droit) lorsqu'il choisit
-- entre l'image et le texte natif.
local function isGlyphFont(font: Font): boolean
	return font.Family == PF.Display.Family
		and font.Weight == Enum.FontWeight.Bold
		and font.Style == Enum.FontStyle.Normal
end

-- Titres en image vivants (#803) et leur mise en page : refaite tous ensemble quand les planches arrivent ou que
-- DebugNativeTitles change (une seule connexion ; table faible en clés et en valeurs : la mise en page n'est retenue
-- que par les connexions de son label, coupées à sa destruction)
local liveTitles: { [TextLabel]: () -> () } = setmetatable({}, { __mode = "kv" }) :: any
local sheetsPublished = PodiumGlyphs.sheets[1] ~= nil and PodiumGlyphs.sheets[1] ~= "rbxassetid://0"
local sheetsLoaded = false
local glyphsWatched = false

-- Cette méthode permet de refaire la mise en page de tous les gros titres en image lorsque leurs conditions communes
-- changent (planches chargées, attribut de debug).
local function relayoutTitles()
	for _, relayout in liveTitles do
		relayout()
	end
end

-- Cette méthode permet de lancer une seule fois le préchargement des planches et l'écoute de DebugNativeTitles
-- lorsque le premier gros titre est posé : tant que les planches ne sont pas chargées, le texte natif reste affiché
-- (sinon le titre serait vide le temps du téléchargement).
local function watchGlyphs()
	if glyphsWatched then
		return
	end
	glyphsWatched = true
	workspace:GetAttributeChangedSignal(NATIVE_TITLES_ATTR):Connect(relayoutTitles)
	if not sheetsPublished then
		return
	end
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, PodiumGlyphs.sheets)
		sheetsLoaded = true
		relayoutTitles()
	end)
end

-- Cette méthode permet de doubler un texte Podium par la police bitmap lorsqu'il dépasse le plafond de TextSize à
-- l'écran (#803) : une ImageLabel par lettre, recalée à chaque changement du texte, de sa taille ou de sa boîte, et qui
-- suit sa couleur et sa transparence ; le texte natif est alors masqué par un UIGradient transparent (sans toucher à
-- sa transparence, à ses fondus ni à sa taille automatique), sinon il reste affiché.
local function attachGlyphs(label: TextLabel)
	local holder = UIKit.frame({
		Name = "PodiumGlyphs",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = label.ZIndex,
		Parent = label,
	})
	local mask = UIKit.create("UIGradient", {
		Name = "PodiumGlyphMask",
		Transparency = NumberSequence.new(1),
		Enabled = false,
		Parent = label,
	})
	local pool: { ImageLabel } = {}
	local used = 0

	-- Cette méthode permet de recopier couleur et transparence du texte sur les lettres lorsqu'elles changent (fondus).
	local function paint()
		for i = 1, used do
			local glyph = pool[i]
			glyph.ImageColor3 = label.TextColor3
			glyph.ImageTransparency = label.TextTransparency
		end
	end

	-- Cette méthode permet de poser les lettres, ou de rendre la main au texte natif, lorsque le titre change.
	local function relayout()
		-- Agrandissement total jusqu'à l'écran (racine Podium x PodiumGrow), lu sur un côté en Offset et de taille fixe
		local size = label.Size
		local auto = label.AutomaticSize
		local fixedY = size.Y.Scale == 0
			and size.Y.Offset > 0
			and auto ~= Enum.AutomaticSize.Y
			and auto ~= Enum.AutomaticSize.XY
		local fixedX = size.X.Scale == 0 and size.X.Offset > 0 and auto == Enum.AutomaticSize.None
		local ratio = if fixedY
			then label.AbsoluteSize.Y / size.Y.Offset
			elseif fixedX then label.AbsoluteSize.X / size.X.Offset
			else 0
		local box = if ratio > 0 then label.AbsoluteSize / ratio else Vector2.zero
		local layout = nil
		if
			sheetsLoaded
			and not workspace:GetAttribute(NATIVE_TITLES_ATTR)
			and ratio > 0
			and box.X > 0
			and label.TextSize * ratio > P.MaxTextSize
			and not label.RichText
			and not label.TextWrapped
			and isGlyphFont(label.FontFace)
		then
			local truncates = label.TextTruncate ~= Enum.TextTruncate.None and auto == Enum.AutomaticSize.None
			local maxWidth = if truncates then box.X else nil
			layout = PodiumGlyphRules.layout(label.Text, PodiumGlyphs, label.TextSize, maxWidth)
		end
		if not layout then
			mask.Enabled = false
			for i = 1, used do
				pool[i].Visible = false
			end
			used = 0
			return
		end
		mask.Enabled = true
		holder.ZIndex = label.ZIndex
		local left = PodiumGlyphRules.alignOffset(label.TextXAlignment.Name, box.X, layout.width)
		local top = PodiumGlyphRules.alignOffset(label.TextYAlignment.Name, box.Y, layout.height)
		for i, item in layout.items do
			local glyph = pool[i]
			if not glyph then
				glyph = UIKit.create("ImageLabel", {
					Name = "Glyph",
					BackgroundTransparency = 1,
					Parent = holder,
				})
				glyph:SetAttribute(GLYPH_ATTR, true)
				pool[i] = glyph
			end
			glyph.Image = PodiumGlyphs.sheets[item.sheet]
			glyph.ImageRectOffset = Vector2.new(item.rectX, item.rectY)
			glyph.ImageRectSize = Vector2.new(item.rectW, item.rectH)
			-- En Scale de la boîte : un Offset de UDim2 est entier, il décalait les lettres d'un px avant agrandissement
			glyph.Position = UDim2.fromScale((left + item.x) / box.X, (top + item.y) / box.Y)
			glyph.Size = UDim2.fromScale(item.w / box.X, item.h / box.Y)
			glyph.ZIndex = label.ZIndex
			glyph.Visible = true
		end
		for i = #layout.items + 1, used do
			pool[i].Visible = false
		end
		used = #layout.items
		paint()
	end

	for _, prop in
		{
			"Text",
			"TextSize",
			"FontFace",
			"TextXAlignment",
			"TextYAlignment",
			"TextTruncate",
			"Size",
			"AbsoluteSize",
			"AutomaticSize",
			"ZIndex",
		}
	do
		label:GetPropertyChangedSignal(prop):Connect(relayout)
	end
	label:GetPropertyChangedSignal("TextColor3"):Connect(paint)
	label:GetPropertyChangedSignal("TextTransparency"):Connect(paint)
	liveTitles[label] = relayout
	watchGlyphs()
	relayout()
end

-- Cette méthode permet de poser un gros titre Podium (même props que `UIKit.podiumText`, `Size` en Offset) lorsqu'il
-- peut dépasser le plafond de TextSize à l'écran (#803) : au-delà, ses lettres sont des images d'une planche Oswald 700
-- rendue à 2x, nettes à toute taille ; en dessous, ou pour une lettre absente de la planche, texte natif inchangé.
-- Le titre reste un TextLabel : texte, taille (ajustement à la largeur), couleur et fondus se pilotent comme avant.
function UIKit.podiumTitle(props: { [string]: any }): TextLabel
	local label = UIKit.podiumText(props)
	attachGlyphs(label)
	return label
end

-- Cette méthode permet de poser un élément incliné de 12° (bouton, pastille, bloc) lorsqu'un écran Podium se construit :
-- `Size` donne la boîte droite (hauteur en Offset), le parallélogramme la déborde de la moitié de son décalage à gauche
-- en bas et à droite en haut, comme un skewX(-12deg) CSS centré. Renvoie la boîte (le contenu, droit, s'y pose) et le
-- remplissage (couleur, transparence, contour). `Stroke` = { Color, Thickness, Transparency } : contour intérieur.
-- `Angle` : autre inclinaison que 12° (rail et poignée des curseurs des Réglages, 20°).
function UIKit.slant(props: { [string]: any }): (Frame, Frame)
	local size: UDim2 = props.Size
	local height = size.Y.Offset
	local angle: number = props.Angle or P.Skew
	local cosAngle = math.cos(math.rad(angle))
	local shift = PodiumRules.skewShift(height, angle)
	local holder = UIKit.frame({
		Name = props.Name or "Slant",
		BackgroundTransparency = 1,
		Position = props.Position or UDim2.new(),
		AnchorPoint = props.AnchorPoint or Vector2.zero,
		Size = size,
		LayoutOrder = props.LayoutOrder or 0,
		ZIndex = props.ZIndex or 1,
		Visible = if props.Visible == nil then true else props.Visible,
		Parent = props.Parent,
	})
	local clip = UIKit.frame({
		Name = "Clip",
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Position = UDim2.fromOffset(-shift / 2, 0),
		Size = UDim2.new(1, shift, 1, 0),
		ZIndex = 0,
		Parent = holder,
	})
	local fill = UIKit.frame({
		Name = "Fill",
		BackgroundColor3 = props.Color or PC.Ink,
		BackgroundTransparency = props.Transparency or 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Rotation = angle,
		Size = UDim2.new(cosAngle, -shift * cosAngle, 0, PodiumRules.rotatedHeight(P.Width * 1.5, height, angle)),
		ZIndex = 0,
		Parent = clip,
	})
	local stroke = props.Stroke
	if stroke then
		local thickness = stroke.Thickness or 3
		local border = UIKit.create("UIStroke", {
			Color = stroke.Color,
			Thickness = thickness,
			Transparency = stroke.Transparency or 0,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Parent = fill,
		})
		pcall(function()
			(border :: any).BorderStrokePosition = (Enum :: any).BorderStrokePosition.Inner
		end)
		-- Haut et bas : le rectangle tourné dépasse du cadre, son contour n'y passe pas
		for _, bottom in { false, true } do
			UIKit.frame({
				Name = if bottom then "StrokeBottom" else "StrokeTop",
				BackgroundColor3 = stroke.Color,
				BackgroundTransparency = stroke.Transparency or 0,
				Position = if bottom then UDim2.new(0, 0, 1, -thickness) else UDim2.fromOffset(shift, 0),
				Size = UDim2.new(1, -shift, 0, thickness),
				ZIndex = 0,
				Parent = clip,
			})
		end
	end
	return holder, fill
end

-- Cette méthode permet de tracer le contour en pointillés d'un élément incliné de `size` px de maquette (boîte droite
-- d'un `UIKit.slant`) lorsqu'une place libre ou en attente du lobby est posée (`border: dashed` de la maquette) : tirets
-- de `dash` px tous les `dash + gap` px, à plat en haut et en bas, inclinés de 12° sur les côtés. Renvoie le cadre.
function UIKit.dashedSlant(
	parent: GuiObject,
	size: Vector2,
	color: Color3,
	transparency: number,
	thickness: number,
	dash: number,
	gap: number
): Frame
	local holder = UIKit.frame({
		Name = "Dashes",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1,
		Parent = parent,
	})
	local shift = PodiumRules.skewShift(size.Y)
	local pitch = dash + gap
	-- Cette méthode permet de poser un tiret centré en (x, y), de longueur `length`, droit ou incliné.
	local function tick(x: number, y: number, length: number, vertical: boolean)
		UIKit.frame({
			Name = "Dash",
			BackgroundColor3 = color,
			BackgroundTransparency = transparency,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(x, y),
			Size = if vertical then UDim2.fromOffset(thickness, length) else UDim2.fromOffset(length, thickness),
			Rotation = if vertical then P.Skew else 0,
			Parent = holder,
		})
	end
	-- Haut (décalé à droite) et bas (décalé à gauche), comme un skewX(-12deg) centré
	local count = math.max(1, math.floor((size.X + gap) / pitch))
	local start = (size.X - (count * pitch - gap)) / 2
	for i = 0, count - 1 do
		local x = start + i * pitch + dash / 2
		tick(x + shift / 2, thickness / 2, dash, false)
		tick(x - shift / 2, size.Y - thickness / 2, dash, false)
	end
	-- Côtés : du bas vers le haut, le long de la pente de 12°
	local edge = size.Y / math.cos(math.rad(P.Skew))
	local sideCount = math.max(1, math.floor((edge + gap) / pitch))
	local sideStart = (edge - (sideCount * pitch - gap)) / 2
	for i = 0, sideCount - 1 do
		local t = (sideStart + i * pitch + dash / 2) / edge
		local y = size.Y * (1 - t)
		local offset = -shift / 2 + shift * t
		tick(offset + thickness / 2, y, dash, true)
		tick(size.X + offset - thickness / 2, y, dash, true)
	end
	return holder
end

-- Cette méthode permet de caler la largeur de `target` sur celle de `source` (plus `extra` px de maquette) lorsque le
-- contenu d'un élément Podium change de taille (texte, langue) ; `onFit(largeur)` suit. Une taille automatique ne sert
-- pas ici : elle boucle avec les éléments inclinés, dont les cadres sont en Scale. Un ancêtre rétréci par une UIScale
-- l'annonce par son attribut « FitScale » (barre du menu, #821).
function UIKit.fitWidth(target: GuiObject, source: GuiObject, extra: number, onFit: ((number) -> ())?)
	local function fit()
		local root = source:FindFirstAncestor("PodiumRoot")
		local scale = root and root:GetAttribute("Scale")
		local width = source.AbsoluteSize.X / (if type(scale) == "number" and scale > 0 then scale else 1)
		local ancestor = source.Parent
		while ancestor and ancestor ~= root do
			local shrink = ancestor:GetAttribute("FitScale")
			if type(shrink) == "number" and shrink > 0 then
				width /= shrink
			end
			ancestor = ancestor.Parent
		end
		target.Size = UDim2.new(0, width + extra, target.Size.Y.Scale, target.Size.Y.Offset)
		if onFit then
			onFit(width)
		end
	end
	source:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	task.defer(fit)
end

-- Ciel neutre des rendus d'arme (#772) : sans `Sky`, un ViewportFrame n'a pas d'éclairage d'environnement et les skins
-- (normal map, rugosité) paraissent plats et flous. Côtés : image grise sombre déjà publiée (décor de #772), haut et
-- bas : texture grise du moteur ; rien à publier.
local ENV_SKY_SIDE = "rbxassetid://78255567370244"
local ENV_SKY_POLE = "rbxasset://textures/SurfacesDefault.png"
local envSkySource: Sky? = nil

-- Cette méthode permet de donner un ciel neutre à un rendu d'arme lorsqu'il doit montrer le relief et les reflets du skin.
function UIKit.addEnvironmentSky(viewport: ViewportFrame): Sky
	if not envSkySource then
		local source = Instance.new("Sky")
		source.Name = "EnvironmentSky"
		source.SkyboxBk = ENV_SKY_SIDE
		source.SkyboxFt = ENV_SKY_SIDE
		source.SkyboxLf = ENV_SKY_SIDE
		source.SkyboxRt = ENV_SKY_SIDE
		source.SkyboxUp = ENV_SKY_POLE
		source.SkyboxDn = ENV_SKY_POLE
		source.CelestialBodiesShown = false
		source.StarCount = 0
		envSkySource = source
	end
	local sky = (envSkySource :: Sky):Clone()
	sky.Parent = viewport
	return sky
end

-- Cette méthode permet de poser (ou de redessiner) les losanges d'une rareté lorsqu'une carte, un filtre ou une pastille
-- l'affiche : `count` losanges pleins à la couleur, un losange vide pour 0 (d'origine) ; `css` = taille de la maquette du
-- glyphe ◆. Le cadre prend la largeur de la rangée.
function UIKit.diamonds(holder: Frame, count: number, color: Color3, css: number)
	for _, child in holder:GetChildren() do
		if child.Name == "Diamond" then
			child:Destroy()
		end
	end
	local diagonal = math.floor(css * 0.8 + 0.5)
	local pitch = css * 0.95 + 1.5
	local shown = math.max(count, 1)
	holder.Size = UDim2.fromOffset(math.floor((shown - 1) * pitch + diagonal + 0.5), diagonal)
	local side = diagonal / math.sqrt(2)
	for i = 0, shown - 1 do
		local diamond = UIKit.frame({
			Name = "Diamond",
			BackgroundColor3 = color,
			BackgroundTransparency = if count == 0 then 1 else 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(diagonal / 2 + i * pitch, diagonal / 2),
			Size = UDim2.fromOffset(side, side),
			Rotation = 45,
			Parent = holder,
		})
		if count == 0 then
			UIKit.stroke(diamond, color, 1.5)
		end
	end
end

-- Cette méthode permet de couper le coin haut droit d'un cadre à 45° (`size` px le long de chaque bord) lorsqu'une carte
-- ou un panneau Podium est posé : un carré tourné à la couleur du fond, par-dessus le contenu et le contour.
function UIKit.cutCorner(frame: GuiObject, size: number, color: Color3): Frame
	frame.ClipsDescendants = true
	local side = size * math.sqrt(2)
	return UIKit.frame({
		Name = "CutCorner",
		BackgroundColor3 = color,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(side, side),
		Rotation = 45,
		ZIndex = 50,
		Parent = frame,
	})
end

-- Cette méthode permet de tracer le contour (filet de `thickness` px, intérieur) le long du biais d'un coin coupé par
-- `cutCorner` lorsqu'un cadre cerné d'un UIStroke intérieur doit garder son contour fermé (carte sélectionnée de
-- l'Inventaire) : barre tournée de 45° posée sur le coin, ses bouts débordent et sont coupés par le cadre.
function UIKit.cutCornerEdge(frame: GuiObject, size: number, thickness: number, color: Color3): Frame
	local inset = thickness / 2 / math.sqrt(2) -- milieu du filet, décalé du biais vers l'intérieur du cadre
	return UIKit.frame({
		Name = "CutCornerEdge",
		BackgroundColor3 = color,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, -size / 2 - inset, 0, size / 2 + inset),
		Size = UDim2.fromOffset(size * math.sqrt(2) + 4 * thickness, thickness),
		Rotation = 45,
		ZIndex = 51,
		Parent = frame,
	})
end

-- Cette méthode permet de poser un rectangle tourné de 12° (ou `angle` degrés) dont le bord gauche passe par le point x
-- du bas de `clip` lorsque le grand bloc, son filet ou une bande inclinée est construit (le cadre découpe le haut et le
-- bas).
local function slabRect(clip: Frame, name: string, left: number, size: Vector2, color: Color3, angle: number?): Frame
	local x, y = PodiumRules.slabCenter(left, 0, size.X, angle)
	return UIKit.frame({
		Name = name,
		BackgroundColor3 = color,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, x, 1, y),
		Size = UDim2.fromOffset(size.X, size.Y),
		Rotation = angle or P.Skew,
		ZIndex = 0,
		Parent = clip,
	})
end

-- Cette méthode permet de poser une bande inclinée sur toute la hauteur de `parent` (pied à `left` px de maquette,
-- largeur horizontale `width`, haut décalé vers la droite de `angle` degrés, comme un skewX CSS d'origine « left
-- bottom ») lorsqu'une colonne ou un filet de surcouche est construit (menu en partie : colonne d'encre et filet jaune
-- à 8°) ; elle suit la hauteur de l'écran. Renvoie le rectangle (couleur, transparence).
function UIKit.tiltedBand(
	parent: GuiObject,
	props: {
		name: string,
		left: number,
		width: number,
		angle: number,
		color: Color3,
		zIndex: number?,
	}
): Frame
	local clip = UIKit.frame({
		Name = props.name,
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Size = UDim2.fromScale(1, 1),
		ZIndex = props.zIndex or 0,
		Parent = parent,
	})
	local cosAngle = math.cos(math.rad(props.angle))
	return slabRect(
		clip,
		"Fill",
		props.left,
		Vector2.new(props.width * cosAngle, SLAB_RECT.Y),
		props.color,
		props.angle
	)
end

-- Cette méthode permet de construire le grand bloc coloré incliné des menus Podium (sous la barre du haut jusqu'en bas,
-- pied à SlabLeft, s'étire jusqu'au bord droit), avec ses rayures, le filet jaune à sa gauche et le mot géant en contour
-- répété trois fois, lorsqu'une page Podium se construit ; renvoie de quoi changer sa couleur et son mot. `fullScreen` :
-- le même fond sur tout l'écran (barre comprise, sans filet, mot centré en hauteur), roulette d'ouverture du shop.
function UIKit.podiumSlab(parent: GuiObject, color: Color3, fullScreen: boolean?): PodiumSlab
	local top = if fullScreen then 0 else P.HeaderHeight
	local clip = UIKit.frame({
		Name = "Slab",
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Position = UDim2.fromOffset(0, top),
		Size = UDim2.new(1, 0, 1, -top),
		ZIndex = 0,
		Parent = parent,
	})
	local rect = if fullScreen then SLAB_FULL_RECT else SLAB_RECT
	local fill = slabRect(clip, "Fill", if fullScreen then SLAB_FULL_LEFT else P.SlabLeft, rect, color)
	-- Rayures dans le repère du bloc : parallèles à son bord, StripePitch px d'écart mesurés à l'horizontale
	for i = 0, math.ceil(rect.X / (P.StripePitch * COS_SKEW)) do
		UIKit.frame({
			Name = "Stripe",
			BackgroundColor3 = C.Black,
			BackgroundTransparency = P.StripeTransparency,
			Position = UDim2.fromOffset(i * P.StripePitch * COS_SKEW, 0),
			Size = UDim2.new(0, P.StripeWidth * COS_SKEW, 1, 0),
			ZIndex = 0,
			Parent = fill,
		})
	end
	if not fullScreen then
		slabRect(
			clip,
			"SignalStripe",
			P.SlabStripeLeft,
			Vector2.new(P.SlabStripeWidth * COS_SKEW, SLAB_RECT.Y),
			PC.Signal
		)
	end
	local lineHeight = P.OutlineSize * P.OutlineLineHeight
	-- Plein écran : les trois lignes centrées sur l'écran (la roulette se compose autour du centre)
	local words = UIKit.frame({
		Name = "Words",
		BackgroundTransparency = 1,
		AnchorPoint = if fullScreen then Vector2.new(0.5, 0.5) else Vector2.zero,
		Position = if fullScreen then UDim2.fromScale(0.5, 0.5) else UDim2.fromOffset(PodiumRules.outlineLeft(), 0),
		Size = if fullScreen then UDim2.new(1, 0, 0, SLAB_WORDS * lineHeight) else UDim2.fromScale(1, 1),
		ZIndex = 1,
		Parent = clip,
	})
	local wordsTop = if fullScreen then 0 else PodiumRules.OUTLINE_TOP
	local labels: { TextLabel } = {}
	for i = 1, SLAB_WORDS do
		local label = UIKit.podiumText({
			Name = "Word" .. i,
			css = P.OutlineSize,
			kind = "display",
			Text = "",
			TextTransparency = 1,
			TextYAlignment = Enum.TextYAlignment.Center,
			TextXAlignment = if fullScreen then Enum.TextXAlignment.Center else nil,
			AnchorPoint = if fullScreen then Vector2.new(0.5, 0) else nil,
			Position = if fullScreen
				then UDim2.new(0.5, 0, 0, (i - 1) * lineHeight)
				else UDim2.fromOffset(0, wordsTop + (i - 1) * lineHeight),
			Size = UDim2.fromOffset(4000, lineHeight),
			Parent = words,
		})
		local grow = label:FindFirstChild("PodiumGrow")
		local factor = if grow and grow:IsA("UIScale") then grow.Scale else 1
		UIKit.create("UIStroke", {
			Color = PC.Text,
			Thickness = P.OutlineStroke / factor,
			Transparency = P.OutlineTransparency,
			Parent = label,
		})
		table.insert(labels, label)
	end
	return {
		frame = clip,
		-- Cette méthode permet de changer la couleur du bloc lorsque la page ou la rareté montrée change.
		setColor = function(newColor: Color3)
			fill.BackgroundColor3 = newColor
		end,
		-- Cette méthode permet de changer le mot géant (nom propre, non traduit) lorsque le skin ou la page change.
		setWord = function(word: string)
			for _, label in labels do
				label.Text = word
			end
		end,
	}
end

return UIKit
