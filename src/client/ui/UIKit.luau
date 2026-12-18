-- Briques communes des écrans : création d'Instances, texte au thème, tweens, icônes en Frames,
-- mise à l'échelle selon la résolution. Les valeurs de style viennent toutes de UITheme.
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local WalletRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WalletRules"))
local WeaponProfile = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WeaponProfile"))
local WeaponSkins = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WeaponSkins"))
local CharacterAppearance = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CharacterAppearance"))
local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local HUDRules = require(script.Parent.HUDRules)
local UIKitRules = require(script.Parent.UIKitRules)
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

-- Cette méthode permet d'envelopper un morceau de texte riche dans une balise <font> (couleur, taille, famille, graisse)
-- lorsqu'un texte mêle plusieurs styles (« BOT » atténué, suffixe du rang) ; balise écrite en morceaux (cf. LocaleScan).
function UIKit.richFont(text: string, attributes: { [string]: string | number }): string
	local parts = { "<font" }
	for name, value in attributes do
		table.insert(parts, " " .. name .. '="' .. tostring(value) .. '"')
	end
	return table.concat(parts) .. ">" .. text .. "</font>"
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

-- Cette méthode permet de poser l'icône du tir à la tête (ambre par défaut, `color` sinon : os dans le HUD refait, #772
-- étape 5 ; doublée d'une ombre noire décalée) lorsqu'une ligne du kill feed ou l'écran de mort signale un kill à la
-- tête ; renvoie son cadre, à la taille de l'icône.
function UIKit.headshotIcon(
	parent: GuiObject,
	size: number,
	shadowOffset: number,
	props: { [string]: any }?,
	color: Color3?
): Frame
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
			ImageColor3 = if shadow then C.Black else color or C.Accent,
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
-- habillée du skin `skinId` (#268, nil : d'origine). `small` (#772, petits rendus de l'Inventaire : cartes, emplacements) :
-- arme cadrée à la hauteur du cadre, crosse calée à gauche et canon coupé par le bord droit s'il dépasse (maquette), et
-- éclairée de face, plus fort : à cette taille, l'éclairage du grand rendu la laissait sombre et grise. `whole` (avec
-- `small`, emplacements de la colonne, reprise de #772) : arme entière, jamais coupée, même éclairage de face.
function UIKit.weaponSilhouette(
	parent: GuiObject,
	viewmodelName: string,
	aspect: number,
	textured: boolean?,
	skinId: string?,
	small: boolean?,
	whole: boolean?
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
	local halfHeight = math.max(extents.X / 2 / aspect, extents.Y / 2) * 1.08
	local shift = 0
	if small then
		-- Marge de 4 % ; une arme bien plus longue que le cadre (AWP) est cadrée à la hauteur et décalée pour que sa
		-- crosse touche presque le bord gauche, le canon sortant à droite ; une autre (M9) tient entière dans le cadre
		local fitHalf = math.max(extents.X / 2 / aspect, extents.Y / 2)
		halfHeight = fitHalf * UIKitRules.SMALL_ART_MARGIN
		if not whole and UIKitRules.smallArtCrops(extents.X, extents.Y, aspect) then
			halfHeight = extents.Y / 2 * UIKitRules.SMALL_ART_MARGIN
			-- Caméra déplacée vers la crosse (-X du profil, à gauche de l'image : la pointe est à droite)
			shift = -(extents.X / 2 - halfHeight * aspect * (1 - UIKitRules.SMALL_ART_EDGE))
		end
	end
	local distance = halfHeight / math.tan(math.rad(fov / 2)) + extents.Z
	local camera = UIKit.create("Camera", { FieldOfView = fov, Parent = viewport })
	camera.CFrame = profile * CFrame.new(shift, 0, distance)
	viewport.CurrentCamera = camera
	if small and textured then
		viewport.Ambient = C.White
		viewport.LightDirection = (camera.CFrame.LookVector - camera.CFrame.UpVector * 0.3).Unit
	end
	return viewport
end

-- Ciel neutre des rendus d'arme (#772, reprise de l'étape 2) : sans Sky enfant, un ViewportFrame n'a pas d'éclairage
-- d'environnement (doc Roblox), normal map et rugosité des SurfaceAppearance restent sans effet et le skin paraît flou.
-- Côtés : l'image grise du décor des menus (MenuDecor.IMAGE, déjà publiée et préchargée), sombre, pour garder les noirs
-- (canon, manche) gris-noir ; haut et bas : une texture grise du moteur, claire, qui fait ressortir le relief. Mesuré
-- (Irezumi, 1280 x 720) : netteté +50 %, noirs 13 → 34 à 48, neutres ; le ciel de la map les bleuissait (B - R +20),
-- la texture claire partout les montait à 59. Pas d'asset à publier.
local ENV_SKY_SIDE = "rbxassetid://78255567370244"
local ENV_SKY_POLE = "rbxasset://textures/SurfacesDefault.png"
local envSkySource: Sky? = nil

-- Cette méthode permet de donner l'éclairage d'environnement neutre à un rendu d'arme lorsqu'il doit montrer le relief
-- de son skin (grand rendu, colonne de l'Inventaire) : clone d'un seul Sky source, créé au premier appel.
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
function UIKit.scaledRoot(gui: ScreenGui, edge: boolean?): Frame
	local root = UIKit.frame({ Name = "Root", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = gui })
	local scale = UIKit.create("UIScale", { Parent = root })
	local floorTexts: (() -> ())? = nil
	local function update()
		local camera = workspace.CurrentCamera
		local height = camera and camera.ViewportSize.Y or UITheme.Layout.ReferenceHeight
		local s = math.clamp(height / UITheme.Layout.ReferenceHeight, 0.75, 1.6)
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
	ViewportFrame = { "BackgroundTransparency", "ImageTransparency" }, -- rendus d'arme de l'Inventaire (#772)
	ScrollingFrame = { "BackgroundTransparency", "ScrollBarImageTransparency" },
	UIStroke = { "Transparency" },
}

-- Reliquats de transparence d'un fondu en cours, par racine : un second fondu lancé en plein vol repart des vraies valeurs.
local activeFades: { [Instance]: { [Instance]: { [string]: number } } } = setmetatable({}, { __mode = "k" }) :: any
-- Numéro du dernier fondu lancé par racine : un fondu d'entrée lancé pendant une sortie l'annule (#772, changement de page)
local fadeGenerations: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de relever les transparences de repos d'une arborescence lorsqu'un fondu commence, ou de reprendre
-- celles d'un fondu encore en vol.
local function restValues(root: Instance): { [Instance]: { [string]: number } }
	local rest = activeFades[root]
	if rest then
		return rest
	end
	rest = {}
	for _, inst in root:GetDescendants() do
		local props = FADE_PROPS[inst.ClassName]
		if props then
			local values = {}
			for _, prop in props do
				values[prop] = (inst :: any)[prop]
			end
			rest[inst] = values
		end
	end
	activeFades[root] = rest
	return rest
end

-- Cette méthode permet de donner un nouveau numéro de fondu à une racine lorsqu'un fondu commence.
local function nextFade(root: Instance): number
	local generation = (fadeGenerations[root] or 0) + 1
	fadeGenerations[root] = generation
	return generation
end

-- Cette méthode permet de faire apparaître une arborescence d'éléments en jouant la transparence de chacun lorsqu'un
-- groupe doit apparaître sans CanvasGroup ; `delay` retarde le début.
function UIKit.fadeIn(root: Instance, info: TweenInfo, delay: number?)
	local rest = restValues(root)
	local generation = nextFade(root)
	for inst, values in rest do
		for prop in values do
			(inst :: any)[prop] = 1
		end
	end
	task.delay(delay or 0, function()
		if fadeGenerations[root] ~= generation then
			return
		end
		for inst, values in rest do
			if inst.Parent then
				UIKit.tween(inst, info, values)
			end
		end
		task.delay(info.Time, function()
			if activeFades[root] == rest and fadeGenerations[root] == generation then
				activeFades[root] = nil
			end
		end)
	end)
end

-- Cette méthode permet de faire disparaître une arborescence en fondu (sans CanvasGroup) lorsqu'une page du menu sort
-- (#772 : Motion.Exit) ; `onDone` est appelé une fois tout transparent (la page s'y masque), puis les transparences de
-- repos sont remises. Un fondu d'entrée lancé entre-temps annule la fin.
function UIKit.fadeOut(root: Instance, info: TweenInfo, onDone: (() -> ())?)
	local rest = restValues(root)
	local generation = nextFade(root)
	local tweens: { Tween } = {}
	for inst, values in rest do
		if inst.Parent then
			local goals = {}
			for prop in values do
				goals[prop] = 1
			end
			table.insert(tweens, UIKit.tween(inst, info, goals))
		end
	end
	task.delay(info.Time, function()
		if fadeGenerations[root] ~= generation then
			return
		end
		if onDone then
			onDone()
		end
		-- Tweens arrêtés avant la remise : leur dernière image, si elle passait après, laissait tout transparent, et le
		-- fondu d'entrée suivant relevait ces valeurs comme repos (page vide au retour des Réglages, #772 étape 3)
		for _, tween in tweens do
			tween:Cancel()
		end
		for inst, values in rest do
			for prop, value in values do
				(inst :: any)[prop] = value
			end
		end
		if activeFades[root] == rest then
			activeFades[root] = nil
		end
	end)
end

-- Cette méthode permet de faire apparaître un cadre en fondu avec un léger glissement lorsqu'un écran entre ;
-- `dy` est le décalage vertical de départ (px), `delay` le retard avant l'animation.
function UIKit.reveal(group: GuiObject, delay: number?, dy: number?)
	local target = group:GetAttribute("RestPosition") or group.Position
	group:SetAttribute("RestPosition", target)
	-- Mouvement réduit (#772) : fondu seulement, sans montée
	group.Position = target + UDim2.fromOffset(0, if UIKit.reducedMotion() then 0 else dy or 14)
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

--------------------------------------------------------------------------------------------------------------------------
-- Composants de la charte de la refonte (#772, docs/ui.md « Charte »). Rectangulaires, sans arrondi ni contour ; états
-- calculés par UIKitRules (repos, survol, appui 0,97, indisponible, actif), focus manette par SelectionImageObject.
-- Cotes en px de maquette (720 de haut), relevées dans docs/ui/refonte/sources/Composants.dc.html et Reglages.dc.html.
--------------------------------------------------------------------------------------------------------------------------

local F = UITheme.Fonts
local TS = UITheme.TextSize
local SURF = UITheme.Surface

-- stylua: ignore
local KIT = {
	ButtonSize       = Vector2.new(220, 56),
	Ring             = 3,  -- anneau d'une carte, anneau de focus, trait d'onglet
	FocusGap         = 3,  -- écart entre le composant et l'anneau de focus, rempli de Night
	TagHeight        = 22, -- étiquette « Équipé », coche « possédé », pastille
	OwnedPadding     = 7,  -- marge des étiquettes à coche (« Équipé », « possédé »)
	TagGap           = 5,  -- écart entre la coche et « Équipé »
	ChoiceHeight     = 48,
	ChoicePadding    = 16,
	OptionHeight     = 40,
	OptionMinWidth   = 112,
	OptionPadding    = 14,
	OptionGap        = 2,
	SliderHeight     = 44, -- zone cliquable du curseur
	SliderTrack      = 4,
	SliderKnob       = 22,
	SliderGap        = 24, -- entre la piste et la valeur
	SliderValueWidth = 56,
	KeyMinWidth      = 40,
	KeyHeight        = 36,
	KeyPadding       = 10,
	KeyWaitPadding   = 12,
	TabHeight        = 44,
	TabPadding       = 13, -- marge de chaque côté d'un onglet de la barre du haut
	TabBadgeGap      = 6,
	FilterHeight     = 32, -- filtres d'une grille (sources/Inventaire.dc.html, la page validée)
	FilterGap        = 6,
	FilterPadding    = 10, -- marge de chaque côté d'un filtre ; son trait couvre toute sa largeur
	FilterItemGap    = 8,  -- entre losanges, nom et nombre d'un filtre
	CardSize         = Vector2.new(170, 106),
	CardArtAspect    = 330 / 97, -- largeur / hauteur du rendu de l'arme dans la carte
}
UIKit.KIT = KIT

-- Cette méthode permet de savoir si le joueur a demandé moins de mouvement (réglage Roblox) lorsqu'un composant
-- s'anime : alors fondus seulement, sans échelle ni glissement.
function UIKit.reducedMotion(): boolean
	local ok, value = pcall(function()
		return (GuiService :: any).ReducedMotionEnabled
	end)
	return ok and value == true
end

-- Cette méthode permet de poser des propriétés d'un coup ou en interpolation de survol lorsqu'un composant change d'état.
local function paint(target: Instance, goals: { [string]: any }, instant: boolean)
	if instant then
		for key, value in goals do
			(target :: any)[key] = value
		end
	else
		UIKit.tween(target, Motion.Hover, goals)
	end
end

-- Cette méthode permet de fusionner des propriétés données par l'appelant dans les valeurs par défaut d'un composant
-- lorsqu'il est créé (l'appelant gagne).
local function merged(defaults: { [string]: any }, props: { [string]: any }?): { [string]: any }
	if props then
		for key, value in props do
			defaults[key] = value
		end
	end
	return defaults
end

-- Cette méthode permet de tracer un cadre de quatre bandes pleines (sans UIStroke, cotes exactes) lorsqu'un anneau est
-- dessiné ; `inset` : retrait depuis le bord du parent. Renvoie les quatre bandes.
local function ringEdges(
	parent: GuiObject,
	thickness: number,
	inset: number,
	color: Color3,
	transparency: number
): { Frame }
	local edges = {}
	local inner = inset + thickness
	-- stylua: ignore
	local specs = {
		{ "Top",    Vector2.new(0, 0), UDim2.fromOffset(inset, inset),       UDim2.new(1, -2 * inset, 0, thickness) },
		{ "Bottom", Vector2.new(0, 1), UDim2.new(0, inset, 1, -inset),       UDim2.new(1, -2 * inset, 0, thickness) },
		{ "Left",   Vector2.new(0, 0), UDim2.fromOffset(inset, inner),       UDim2.new(0, thickness, 1, -2 * inner) },
		{ "Right",  Vector2.new(1, 0), UDim2.new(1, -inset, 0, inner),       UDim2.new(0, thickness, 1, -2 * inner) },
	}
	for _, spec in specs do
		table.insert(
			edges,
			UIKit.frame({
				Name = "Ring" .. spec[1],
				AnchorPoint = spec[2],
				Position = spec[3],
				Size = spec[4],
				BackgroundColor3 = color,
				BackgroundTransparency = transparency,
				ZIndex = 5,
				Parent = parent,
			})
		)
	end
	return edges
end

local focusTemplate: Frame? = nil

-- Cette méthode permet d'obtenir l'anneau de focus manette (os, 3 px, posé à 3 px hors du composant, écart rempli de
-- Night comme la maquette) lorsqu'un composant devient sélectionnable ; un seul modèle partagé, jamais parenté.
function UIKit.focusRing(): Frame
	if focusTemplate then
		return focusTemplate
	end
	local outer = KIT.FocusGap + KIT.Ring
	local ring = UIKit.frame({
		Name = "FocusRing",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(-outer, -outer),
		Size = UDim2.new(1, 2 * outer, 1, 2 * outer),
	})
	ringEdges(ring, KIT.Ring, 0, C.Bone, 0)
	ringEdges(ring, KIT.FocusGap, KIT.Ring, C.Night, 0)
	focusTemplate = ring
	return ring
end

-- Cette méthode permet de brancher l'anneau de focus manette sur un élément sélectionnable lorsqu'un composant est créé.
function UIKit.setFocusRing(target: GuiObject)
	target.Selectable = true
	target.SelectionImageObject = UIKit.focusRing()
end

-- Cette méthode permet de donner à un petit visuel une zone cliquable invisible de 44 px au moins, centrée sur lui,
-- lorsqu'il est plus petit (taille lue dans son `Size` en offset) ; renvoie le bouton de la zone.
function UIKit.hitArea(visual: GuiObject): TextButton
	local width, height = UIKitRules.hitSize(visual.Size.X.Offset, visual.Size.Y.Offset)
	local hit = UIKit.button({
		Name = "HitArea",
		Text = "",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(width, height),
		ZIndex = visual.ZIndex + 1,
		Parent = visual,
	})
	UIKit.setFocusRing(hit)
	return hit
end

export type StateBinding = {
	refresh: (instant: boolean?) -> (),
	setEnabled: (enabled: boolean) -> (),
	isEnabled: () -> boolean,
}

-- Cette méthode permet de suivre survol, appui et disponibilité d'un bouton lorsqu'un composant de la charte change
-- d'aspect : `apply(état, instantané)` repeint à chaque changement ; l'échelle d'appui (0,97, Press) est animée ici.
function UIKit.bindStates(
	button: GuiButton,
	apply: (state: UIKitRules.State, instant: boolean) -> (),
	pressScale: boolean?
): StateBinding
	local hovered, pressed, enabled = false, false, true
	local scale = if pressScale == false then nil else UIKit.create("UIScale", { Parent = button })
	-- Cette méthode permet de repeindre le composant et son échelle lorsque l'un des trois drapeaux change.
	local function refresh(instant: boolean?)
		local state = UIKitRules.state(enabled, pressed, hovered)
		apply(state, instant == true)
		if scale then
			local target = if UIKit.reducedMotion() then 1 else UIKitRules.scale(state)
			if instant then
				scale.Scale = target
			else
				UIKit.tween(scale, if state == "press" then Motion.Press else Motion.Hover, { Scale = target })
			end
		end
	end
	button.MouseEnter:Connect(function()
		hovered = true
		refresh()
	end)
	button.MouseLeave:Connect(function()
		hovered, pressed = false, false
		refresh()
	end)
	button.MouseButton1Down:Connect(function()
		if enabled then
			pressed = true
			refresh()
		end
	end)
	button.InputEnded:Connect(function(input)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			pressed = false
			-- Au doigt, pas de MouseLeave fiable : le survol s'arrête avec le toucher
			if kind == Enum.UserInputType.Touch then
				hovered = false
			end
			refresh()
		end
	end)
	refresh(true)
	return {
		refresh = refresh,
		setEnabled = function(value: boolean)
			if enabled == value then
				return
			end
			enabled = value
			button.Active = value
			button.Selectable = value
			if not value then
				pressed = false
			end
			refresh()
		end,
		isEnabled = function()
			return enabled
		end,
	}
end

export type Control = {
	Instance: GuiButton,
	setEnabled: (enabled: boolean) -> (),
	onActivated: (callback: () -> ()) -> RBXScriptConnection,
	-- Repeint l'état courant (boutons de la charte) : après un fondu de page, qui remet les transparences relevées à son
	-- début même si l'état a changé pendant ce temps
	refresh: ((instant: boolean?) -> ())?,
}

-- Cette méthode permet de relier l'activation d'un composant à un rappel lorsqu'il est disponible (souris, doigt ou
-- bouton A de la manette) ; un composant indisponible ne rappelle pas.
local function activator(button: GuiButton, binding: StateBinding): (callback: () -> ()) -> RBXScriptConnection
	return function(callback: () -> ())
		return button.Activated:Connect(function()
			if binding.isEnabled() then
				callback()
			end
		end)
	end
end

-- Cette méthode permet de créer un bouton de la charte (220 x 56, Display 24, capitales données par l'appelant) lorsqu'un
-- écran pose son action principale (`primary`, ambre : une seule par écran) ou secondaire.
local function chartButton(
	kind: "primary" | "secondary",
	parent: Instance,
	label: string,
	props: { [string]: any }?
): Control
	local btn = UIKit.button(merged({
		Name = if kind == "primary" then "PrimaryButton" else "SecondaryButton",
		Text = label,
		Size = UDim2.fromOffset(KIT.ButtonSize.X, KIT.ButtonSize.Y),
		FontFace = F.Display,
		TextSize = TS.Button,
		Parent = parent,
	}, props))
	UIKit.setFocusRing(btn)
	local binding = UIKit.bindStates(btn, function(state, instant)
		local look = UIKitRules.buttonVisual(kind, state)
		paint(btn, {
			BackgroundColor3 = look.background,
			BackgroundTransparency = look.backgroundTransparency,
			TextColor3 = look.text,
			TextTransparency = look.textTransparency,
		}, instant)
	end)
	return {
		Instance = btn,
		setEnabled = binding.setEnabled,
		onActivated = activator(btn, binding),
		refresh = binding.refresh,
	}
end

-- Cette méthode permet de créer le bouton principal ambre (ÉQUIPER, OUVRIR…) lorsqu'un écran pose son unique action
-- principale ; survol AccentHover, appui AccentPress à 0,97, indisponible en os à 0,92.
function UIKit.primaryButton(parent: Instance, label: string, props: { [string]: any }?): Control
	return chartButton("primary", parent, label, props)
end

-- Cette méthode permet de créer un bouton secondaire (os à 0,84, 0,74 au survol, 0,90 à l'appui) lorsqu'un écran
-- propose une action neutre à côté de l'action principale.
function UIKit.secondaryButton(parent: Instance, label: string, props: { [string]: any }?): Control
	return chartButton("secondary", parent, label, props)
end

export type Choice = Control & {
	setActive: (active: boolean) -> (),
	Label: TextLabel,
}

-- Cette méthode permet de créer un choix de la colonne de gauche (emplacement, catégorie, caisse : voile à 0,40, 0,20 au
-- survol, actif en aplat os à texte Ground) lorsqu'une page propose de choisir ; pleine largeur du parent par défaut.
function UIKit.choice(parent: Instance, label: string, props: { [string]: any }?): Choice
	local btn = UIKit.button(merged({
		Name = "Choice",
		Text = "",
		Size = UDim2.new(1, 0, 0, KIT.ChoiceHeight),
		BackgroundColor3 = C.Veil,
		Parent = parent,
	}, props))
	local text = UIKit.text({
		Name = "Label",
		Text = label,
		FontFace = F.BodyBold,
		TextSize = TS.Label,
		TextColor3 = C.Bone,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(KIT.ChoicePadding, 0),
		Size = UDim2.new(1, -2 * KIT.ChoicePadding, 1, 0),
		ZIndex = btn.ZIndex,
		Parent = btn,
	})
	UIKit.setFocusRing(btn)
	local active = false
	local binding = UIKit.bindStates(btn, function(state, instant)
		local look = UIKitRules.choiceVisual(state, active)
		paint(
			btn,
			{ BackgroundColor3 = look.background, BackgroundTransparency = look.backgroundTransparency },
			instant
		)
		paint(text, { TextColor3 = look.text, TextTransparency = look.textTransparency }, instant)
	end)
	return {
		Instance = btn,
		Label = text,
		setEnabled = binding.setEnabled,
		onActivated = activator(btn, binding),
		setActive = function(value: boolean)
			if active ~= value then
				active = value
				binding.refresh()
			end
		end,
	}
end

-- Cette méthode permet de dessiner une coche (12 x 10, trait de 2,4 px) lorsqu'une étiquette ou un bouton dit « fait » ou
-- « possédé ».
function UIKit.checkIcon(parent: GuiObject, color: Color3): Frame
	local box = iconBox(parent, Vector2.new(12, 10), "CheckIcon")
	UIKit.line(box, 1, 5, 4.5, 8.5, 2.4, color)
	UIKit.line(box, 4.5, 8.5, 11, 1, 2.4, color)
	return box
end

-- Cette méthode permet de poser les losanges d'une rareté (8 x 8 tournés de 45°, 4 px d'écart : 4, 3, 2 ou 1) lorsqu'une
-- carte ou une ligne montre la rareté d'un skin ; skin d'origine : cadre vide.
function UIKit.rarityDiamonds(parent: Instance, rarity: string?, props: { [string]: any }?): Frame
	local count = UIKitRules.diamondCount(rarity)
	local color = UIKitRules.diamondColor(rarity) or C.Bone
	local size, gap = UITheme.Layout.Diamond, UITheme.Layout.DiamondGap
	local box = UIKit.frame(merged({
		Name = "Rarity",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(math.max(0, count * (size + gap) - gap), size),
		Parent = parent,
	}, props))
	for i = 0, count - 1 do
		UIKit.frame({
			Name = "Diamond" .. (i + 1),
			Position = UDim2.fromOffset(i * (size + gap), 0),
			Size = UDim2.fromOffset(size, size),
			Rotation = 45,
			BackgroundColor3 = color,
			ZIndex = box.ZIndex,
			Parent = box,
		})
	end
	return box
end

-- Cette méthode permet de poser l'étiquette d'une carte (en haut à droite, 22 px) lorsqu'un skin est équipé (« Équipé »,
-- os, texte Ground) ou déjà possédé dans le shop (coche seule sur TextSoft) ; renvoie l'étiquette.
local function cardTag(parent: GuiObject, kind: "equipped" | "owned"): GuiObject
	if kind == "equipped" then
		-- Coche puis « Équipé » (sources/Inventaire.dc.html : 7 px de marge, 5 px entre la coche et le mot)
		local tag = UIKit.frame({
			Name = "Tag",
			BackgroundColor3 = C.Bone,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, KIT.TagHeight),
			ZIndex = 4,
			Parent = parent,
		})
		UIKit.padding(tag, 0, KIT.OwnedPadding, 0, KIT.OwnedPadding)
		UIKit.create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, KIT.TagGap),
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = tag,
		})
		local check = UIKit.checkIcon(tag, C.Ground)
		check.LayoutOrder = 1
		check.ZIndex = 5
		UIKit.text({
			Name = "Label",
			Text = "Équipé",
			FontFace = F.BodyBold,
			TextSize = TS.Detail,
			TextColor3 = C.Ground,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, KIT.TagHeight),
			LayoutOrder = 2,
			ZIndex = 5,
			Parent = tag,
		})
		return tag
	end
	local tag = UIKit.frame({
		Name = "Tag",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(2 * KIT.OwnedPadding + 12, KIT.TagHeight),
		BackgroundColor3 = C.TextSoft,
		ZIndex = 4,
		Parent = parent,
	})
	local check = UIKit.checkIcon(tag, C.Ground)
	check.AnchorPoint = Vector2.new(0.5, 0.5)
	check.Position = UDim2.fromScale(0.5, 0.5)
	return tag
end

export type SkinCardOptions = {
	viewmodel: string,
	skinId: string?, -- nil : skin d'origine
	rarity: string?, -- id de ShopCatalog.RARITIES ; nil : d'origine (fond CardOrigin, sans losange)
	name: string,
	size: Vector2?, -- 170 x 106 par défaut (5 cartes par ligne, 12 px d'écart)
	detail: string?, -- texte TextSoft à droite du nom (chance d'un skin dans le shop, « 6,67 % »)
}

export type SkinCard = Control & {
	setWatched: (watched: boolean) -> (),
	setTag: (kind: ("equipped" | "owned")?) -> (),
}

-- Cette méthode permet de créer une carte de skin (fond de rareté, losanges, rendu de l'arme habillée, nom, anneau os
-- de 3 px : 0,55 au survol, plein quand elle est regardée) lorsqu'une grille d'inventaire ou de shop est construite.
function UIKit.skinCard(parent: Instance, options: SkinCardOptions, props: { [string]: any }?): SkinCard
	local size = options.size or KIT.CardSize
	local btn = UIKit.button(merged({
		Name = "SkinCard",
		Text = "",
		Size = UDim2.fromOffset(size.X, size.Y),
		BackgroundColor3 = UIKitRules.cardBackground(options.rarity),
		ClipsDescendants = true,
		Parent = parent,
	}, props))
	-- Rendu de l'arme : 3 px des bords, 22 px du haut, rapport 330 / 97 (maquette)
	local artWidth = size.X - 6
	local art = UIKit.frame({
		Name = "Art",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(3, 22),
		Size = UDim2.fromOffset(artWidth, math.round(artWidth / KIT.CardArtAspect)),
		Parent = btn,
	})
	UIKit.weaponSilhouette(art, options.viewmodel, KIT.CardArtAspect, true, options.skinId, true)
	UIKit.rarityDiamonds(btn, options.rarity, { Position = UDim2.fromOffset(12, 8), ZIndex = 2 })
	-- Bas de la carte : nom à gauche (coupé par « … »), détail en TextSoft calé à droite (chance du shop, #772 étape 7)
	local bottom = UIKit.frame({
		Name = "Bottom",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 10, 1, -7),
		Size = UDim2.new(1, -20, 0, 20),
		ZIndex = 3,
		Parent = btn,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
		Parent = bottom,
	})
	local nameLabel = UIKit.text({
		Name = "SkinName",
		Text = options.name,
		FontFace = F.BodySemi,
		TextSize = TS.Detail,
		TextColor3 = C.Bone,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.fromScale(0, 1),
		LayoutOrder = 1,
		ZIndex = 3,
		Parent = bottom,
	})
	UIKit.create("UIFlexItem", { FlexMode = Enum.UIFlexMode.Fill, Parent = nameLabel })
	if options.detail then
		UIKit.text({
			Name = "Detail",
			Text = options.detail,
			FontFace = F.BodySemi,
			TextSize = TS.Detail,
			TextColor3 = C.TextSoft,
			TextXAlignment = Enum.TextXAlignment.Right,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromScale(0, 1),
			LayoutOrder = 2,
			ZIndex = 3,
			Parent = bottom,
		})
	end
	local ring = ringEdges(btn, KIT.Ring, 0, C.Bone, 1)
	UIKit.setFocusRing(btn)
	local watched = false
	local binding = UIKit.bindStates(btn, function(state, instant)
		local transparency = UIKitRules.cardRing(state, watched)
		for _, edge in ring do
			paint(edge, { BackgroundTransparency = transparency }, instant)
		end
	end)
	local tag: GuiObject? = nil
	local tagKind: string? = nil
	return {
		Instance = btn,
		setEnabled = binding.setEnabled,
		onActivated = activator(btn, binding),
		setWatched = function(value: boolean)
			if watched ~= value then
				watched = value
				binding.refresh()
			end
		end,
		setTag = function(kind: ("equipped" | "owned")?)
			if kind == tagKind then
				return
			end
			if tag then
				tag:Destroy()
				tag = nil
			end
			tagKind = kind
			if kind then
				tag = cardTag(btn, kind)
			end
		end,
	}
end

-- Onglet ou filtre : `rarity` (losanges devant le nom) et `count` (nombre en TextSoft après le nom) servent aux filtres
-- Onglet : `font` et `textSize` propres à cet onglet (JOUER de la barre du haut : Display 26), sinon ceux de la rangée
export type TabItem = { id: string, label: string, rarity: string?, count: number?, font: Font?, textSize: number? }

export type TabOptions = {
	height: number?,
	padding: number?, -- marge de chaque côté du texte (zone cliquable)
	gap: number?, -- écart entre deux onglets
	textSize: number?,
	underlineY: number?, -- haut du trait de 3 px, depuis le haut de la rangée
	itemGap: number?, -- écart entre les morceaux d'un onglet (losanges, nom, nombre, pastille)
	underlineFull: boolean?, -- trait sous tout l'onglet, marges comprises (filtres), sinon sous le texte seul
	countFont: Font?, -- police du nombre d'un onglet (défaut : Body, graisse normale)
}

export type TabBar = {
	Instance: Frame,
	setActive: (id: string) -> (),
	setBadge: (id: string, count: number) -> (),
	onSelect: (callback: (id: string) -> ()) -> (),
	-- Marge de chaque côté des onglets (px de la rangée) et largeur des onglets sans leurs marges, pour resserrer la
	-- barre du haut sur petit écran (UIKitRules.tabPadding)
	setPadding: (padding: number) -> (),
	textWidth: () -> number,
	count: () -> number,
}

-- Cette méthode permet de créer une rangée d'onglets (TextSoft au repos, os au survol et actif) soulignée d'un trait os
-- de 3 px qui glisse jusqu'à l'onglet actif (Nav) lorsqu'une barre de navigation ou de filtres est construite.
function UIKit.tabs(parent: Instance, items: { TabItem }, options: TabOptions?, props: { [string]: any }?): TabBar
	local opts = options or {}
	local height = opts.height or KIT.TabHeight
	local padding = opts.padding or KIT.TabPadding
	local textSize = opts.textSize or TS.Label
	-- Trait sous la ligne de texte (box-shadow de 3 px de la maquette) : moitié de la rangée plus moitié de l'interligne
	-- CSS (1,5 fois la taille CSS, soit le TextSize divisé par UITheme.CssText) ; propre à chaque onglet de taille à part
	local function underlineAt(size: number): number
		return opts.underlineY or math.floor(height / 2 + size / UITheme.CssText * 0.75)
	end
	local underlineY = underlineAt(textSize)
	local bar = UIKit.frame(merged({
		Name = "Tabs",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, height),
		Parent = parent,
	}, props))
	local row = UIKit.frame({
		Name = "Row",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, height),
		Parent = bar,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, opts.gap or 0),
		Parent = row,
	})
	local underline = UIKit.frame({
		Name = "Underline",
		BackgroundColor3 = C.Bone,
		Position = UDim2.fromOffset(0, underlineY),
		Size = UDim2.fromOffset(0, KIT.Ring),
		Visible = false,
		ZIndex = 2,
		Parent = bar,
	})
	local activeId: string? = nil
	local listeners: { (string) -> () } = {}
	local entries: {
		[string]: { button: TextButton, label: TextLabel, binding: StateBinding, badge: Badge?, underlineY: number },
	} =
		{}
	local paddings: { UIPadding } = {}
	local currentPadding = padding

	-- Cette méthode permet de placer le trait sous le texte de l'onglet actif lorsque l'onglet ou la mise en page change ;
	-- positions lues en px écran, ramenées en px de maquette par le rapport hauteur réelle / hauteur voulue.
	local function placeUnderline(animate: boolean)
		local entry = activeId and entries[activeId]
		if not entry then
			underline.Visible = false
			return
		end
		local factor = bar.AbsoluteSize.Y / height
		if factor <= 0 then
			return
		end
		local under: GuiObject = if opts.underlineFull then entry.button else entry.label
		local x = (under.AbsolutePosition.X - bar.AbsolutePosition.X) / factor
		local width = under.AbsoluteSize.X / factor
		local goals = { Position = UDim2.fromOffset(x, entry.underlineY), Size = UDim2.fromOffset(width, KIT.Ring) }
		if animate and underline.Visible and not UIKit.reducedMotion() then
			UIKit.tween(underline, Motion.Nav, goals)
		else
			underline.Position, underline.Size = goals.Position, goals.Size
		end
		underline.Visible = true
	end

	for index, item in items do
		local button = UIKit.button({
			Name = "Tab_" .. item.id,
			Text = "",
			BackgroundTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, height),
			LayoutOrder = index,
			Parent = row,
		})
		table.insert(paddings, UIKit.padding(button, 0, padding, 0, padding))
		UIKit.create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, opts.itemGap or KIT.TabBadgeGap),
			Parent = button,
		})
		if item.rarity then
			UIKit.rarityDiamonds(button, item.rarity, { LayoutOrder = 0 })
		end
		local label = UIKit.text({
			Name = "Label",
			Text = item.label,
			FontFace = item.font or F.BodySemi,
			TextSize = item.textSize or textSize,
			TextColor3 = C.TextSoft,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, height),
			LayoutOrder = 1,
			Parent = button,
		})
		if item.count then
			-- Nombre de cartes du filtre : TextSoft, graisse normale, actif ou non (maquette)
			UIKit.text({
				Name = "Count",
				Text = tostring(item.count),
				FontFace = opts.countFont or F.Body,
				TextSize = textSize,
				TextColor3 = C.TextSoft,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, height),
				LayoutOrder = 3,
				Parent = button,
			})
		end
		UIKit.setFocusRing(button)
		local binding = UIKit.bindStates(button, function(state, instant)
			paint(label, { TextColor3 = UIKitRules.tabColor(state, activeId == item.id) }, instant)
		end)
		entries[item.id] = {
			button = button,
			label = label,
			binding = binding,
			underlineY = underlineAt(item.textSize or textSize),
		}
		button.Activated:Connect(function()
			for _, listener in listeners do
				listener(item.id)
			end
		end)
		-- Texte traduit ou police chargée : le trait reprend la largeur du texte
		label:GetPropertyChangedSignal("Text"):Connect(function()
			if activeId == item.id then
				task.defer(placeUnderline, false)
			end
		end)
	end
	bar:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		placeUnderline(false)
	end)

	return {
		Instance = bar,
		setActive = function(id: string)
			if activeId == id then
				return
			end
			local previous = activeId
			activeId = id
			for entryId, entry in entries do
				if entryId == id or entryId == previous then
					entry.binding.refresh()
				end
			end
			-- Après la mise en page (premier affichage : tailles encore nulles)
			task.defer(placeUnderline, previous ~= nil)
		end,
		setBadge = function(id: string, count: number)
			local entry = entries[id]
			if not entry then
				return
			end
			if not entry.badge then
				entry.badge = UIKit.badge(entry.button, count, { LayoutOrder = 2 })
			else
				(entry.badge :: Badge).setCount(count)
			end
		end,
		onSelect = function(callback: (string) -> ())
			table.insert(listeners, callback)
		end,
		setPadding = function(value: number)
			if value == currentPadding then
				return
			end
			currentPadding = value
			for _, item in paddings do
				item.PaddingLeft = UDim.new(0, value)
				item.PaddingRight = UDim.new(0, value)
			end
			task.defer(placeUnderline, false)
		end,
		textWidth = function(): number
			-- Px écran ramenés en px de la rangée (échelle de la barre), marges retirées
			local factor = bar.AbsoluteSize.Y / height
			if factor <= 0 then
				return 0
			end
			local total = 0
			for _, entry in entries do
				total += entry.button.AbsoluteSize.X / factor - 2 * currentPadding
			end
			return total + (opts.gap or 0) * math.max(0, #paddings - 1)
		end,
		count = function(): number
			return #paddings
		end,
	}
end

-- Cette méthode permet de créer une rangée de filtres (32 px, 16 px, 10 px de marge, 6 px d'écart, losanges de la
-- rareté et nombre de cartes, trait os de 3 px sous tout le filtre actif) lorsqu'une grille de cartes en propose
-- (Inventaire : à partir de 5 cartes).
function UIKit.filters(parent: Instance, items: { TabItem }, props: { [string]: any }?): TabBar
	return UIKit.tabs(parent, items, {
		height = KIT.FilterHeight,
		padding = KIT.FilterPadding,
		gap = KIT.FilterGap,
		textSize = TS.Detail,
		underlineY = KIT.FilterHeight - KIT.Ring,
		itemGap = KIT.FilterItemGap,
		underlineFull = true,
	}, props)
end

export type Badge = {
	Instance: TextLabel,
	setCount: (count: number) -> (),
}

-- Cette méthode permet de créer une pastille ambre (22 px de haut, nombre en BodyBold 18 sur Ground) lorsqu'il reste des
-- choses à faire ; elle disparaît à zéro et bat (Pop) quand son nombre change.
function UIKit.badge(parent: Instance, count: number, props: { [string]: any }?): Badge
	local label = UIKit.text(merged({
		Name = "Badge",
		FontFace = F.BodyBold,
		TextSize = TS.Label,
		TextColor3 = C.Ground,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = C.Accent,
		BackgroundTransparency = 0,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(KIT.TagHeight, KIT.TagHeight),
		Parent = parent,
	}, props))
	local scale = UIKit.create("UIScale", { Parent = label })
	local current: number? = nil
	-- Cette méthode permet de poser le nombre (texte brut, jamais traduit) et de faire battre la pastille s'il change.
	local function setCount(value: number)
		local text = UIKitRules.badgeText(value)
		label.Visible = text ~= nil
		label.Text = text or ""
		if current ~= nil and value ~= current and text and not UIKit.reducedMotion() then
			-- Même battement que le solde de l'accueil (pulseBalance) : 1,25 puis retour à 1 en Pop
			scale.Scale = 1.25
			UIKit.tween(scale, Motion.Pop, { Scale = 1 })
		end
		current = value
	end
	setCount(count)
	return { Instance = label, setCount = setCount }
end

export type PickerOption = { label: string, value: any }

export type OptionPicker = {
	Instance: Frame,
	setValue: (value: any) -> (),
	getValue: () -> any,
}

-- Cette méthode permet de créer un réglage à choix (toutes les options côte à côte, 40 px de haut, 112 px au moins,
-- 2 px d'écart ; choisie en aplat os) lorsqu'une ligne de Réglages remplace les flèches ‹ › ; `onChange` au clic.
function UIKit.optionPicker(
	parent: Instance,
	options: { PickerOption },
	value: any,
	onChange: ((value: any) -> ())?,
	props: { [string]: any }?
): OptionPicker
	local row = UIKit.frame(merged({
		Name = "Options",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, KIT.OptionHeight),
		Parent = parent,
	}, props))
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, KIT.OptionGap),
		Parent = row,
	})
	local current = value
	local bindings: { StateBinding } = {}
	for index, option in options do
		local btn = UIKit.button({
			Name = "Option" .. index,
			Text = "",
			FontFace = F.BodyBold,
			TextSize = TS.Label,
			BackgroundColor3 = C.Bone,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(KIT.OptionMinWidth, KIT.OptionHeight),
			LayoutOrder = index,
			Parent = row,
		})
		-- Libellé français traduit à l'affichage (un nom propre sans traduction reste tel quel)
		Locale.apply(btn, option.label)
		UIKit.padding(btn, 0, KIT.OptionPadding, 0, KIT.OptionPadding)
		UIKit.setFocusRing(btn)
		local binding = UIKit.bindStates(btn, function(state, instant)
			local look = UIKitRules.optionVisual(state, current == option.value)
			paint(btn, {
				BackgroundColor3 = look.background,
				BackgroundTransparency = look.backgroundTransparency,
				TextColor3 = look.text,
			}, instant)
		end)
		table.insert(bindings, binding)
		btn.Activated:Connect(function()
			if current == option.value then
				return
			end
			current = option.value
			for _, other in bindings do
				other.refresh()
			end
			if onChange then
				onChange(current)
			end
		end)
	end
	return {
		Instance = row,
		setValue = function(newValue: any)
			current = newValue
			for _, binding in bindings do
				binding.refresh(true)
			end
		end,
		getValue = function()
			return current
		end,
	}
end

export type SliderOptions = {
	min: number,
	max: number,
	value: number,
	width: number, -- largeur totale : piste, 24 px, valeur de 56 px
	step: number?,
	format: ((value: number) -> string)?, -- texte de la valeur (sinon le nombre)
	-- Valeur saisissable au clavier (même aspect) : lit le texte tapé, nil s'il n'est pas un nombre (valeur gardée)
	parse: ((text: string) -> number?)?,
	onChange: ((value: number) -> ())?,
}

export type Slider = {
	Instance: Frame,
	setValue: (value: number) -> (),
	getValue: () -> number,
}

-- Cette méthode permet de créer un curseur (piste de 4 px, partie remplie os, bouton rond de 22 px, zone cliquable de
-- 44 px, valeur à droite en Display 22) lorsqu'un réglage numérique est construit ; clic ou glisser à la souris ou au doigt.
function UIKit.slider(parent: Instance, options: SliderOptions, props: { [string]: any }?): Slider
	local container = UIKit.frame(merged({
		Name = "Slider",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(options.width, KIT.SliderHeight),
		Parent = parent,
	}, props))
	local trackWidth = options.width - KIT.SliderGap - KIT.SliderValueWidth
	local hit = UIKit.button({
		Name = "Track",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(trackWidth, KIT.SliderHeight),
		Parent = container,
	})
	local trackTop = (KIT.SliderHeight - KIT.SliderTrack) / 2
	local track = UIKit.frame({
		Name = "Rail",
		Position = UDim2.fromOffset(0, trackTop),
		Size = UDim2.new(1, 0, 0, KIT.SliderTrack),
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = SURF.SliderTrack,
		Parent = hit,
	})
	local fill = UIKit.frame({ Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.Bone, Parent = track })
	local knob = UIKit.frame({
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(KIT.SliderKnob, KIT.SliderKnob),
		BackgroundColor3 = C.Bone,
		ZIndex = 2,
		Parent = track,
	})
	-- Seul élément rond de la charte (« bouton rond de 22 px »)
	UIKit.create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = knob })
	local valueProps = {
		Name = "Value",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		FontFace = F.Display,
		TextSize = TS.Figure,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(KIT.SliderValueWidth, KIT.SliderHeight),
		Parent = container,
	}
	-- Valeur saisissable : un TextBox du même aspect ; sinon un simple texte
	local valueLabel: any
	if options.parse then
		valueProps.ClearTextOnFocus = false
		valueLabel = UIKit.create("TextBox", valueProps)
	else
		valueLabel = UIKit.text(valueProps)
	end
	UIKit.setFocusRing(hit)

	local current = options.value
	-- Cette méthode permet de poser la valeur, la poignée et le texte lorsque le curseur change ; `notify` prévient l'appelant.
	local function apply(value: number, notify: boolean)
		local fraction = UIKitRules.sliderFraction(value, options.min, options.max)
		current = math.clamp(value, options.min, options.max)
		fill.Size = UDim2.fromScale(fraction, 1)
		knob.Position = UDim2.fromScale(fraction, 0.5)
		valueLabel.Text = if options.format then options.format(current) else tostring(current)
		if notify and options.onChange then
			options.onChange(current)
		end
	end
	-- Cette méthode permet de lire la valeur sous le pointeur lorsqu'il clique ou glisse sur la piste.
	local function valueAt(position: Vector3): number
		local fraction = (position.X - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X)
		return UIKitRules.sliderValue(fraction, options.min, options.max, options.step)
	end

	local dragging = false
	-- Cette méthode permet de savoir si une entrée est un clic gauche ou un toucher lorsqu'un glisser commence ou finit.
	local function isPointer(input: InputObject): boolean
		local kind = input.UserInputType
		return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
	end
	hit.InputBegan:Connect(function(input)
		if isPointer(input) then
			dragging = true
			apply(valueAt(input.Position), true)
		end
	end)
	local moved = UserInputService.InputChanged:Connect(function(input)
		local kind = input.UserInputType
		if dragging and (kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch) then
			apply(valueAt(input.Position), true)
		end
	end)
	local ended = UserInputService.InputEnded:Connect(function(input)
		if isPointer(input) then
			dragging = false
		end
	end)
	container.Destroying:Once(function()
		moved:Disconnect()
		ended:Disconnect()
	end)
	local parse = options.parse
	if parse then
		-- Valeur tapée : appliquée à la sortie du champ si elle se lit, sinon la valeur affichée revient
		(valueLabel :: TextBox).FocusLost:Connect(function()
			local typed = parse(valueLabel.Text)
			if typed then
				apply(typed, true)
			else
				apply(current, false)
			end
		end)
	end

	apply(current, false)
	return {
		Instance = container,
		setValue = function(value: number)
			apply(value, false)
		end,
		getValue = function()
			return current
		end,
	}
end

export type KeyBox = Control & {
	setKey: (text: string) -> (),
	setWaiting: (waiting: boolean) -> (),
	refuse: (reason: string) -> (),
}

-- Cette méthode permet de créer une touche réglable (boîte os de 40 px au moins, texte Ground ; en attente : ambre
-- « Appuie… » ; un refus montre son motif 1,5 s à la place) lorsqu'une ligne de Réglages > Touches est construite ;
-- `padding` : marge de chaque côté du texte (KeyPadding par défaut, aussi en attente).
function UIKit.keyBox(parent: Instance, keyText: string, props: { [string]: any }?, padding: number?): KeyBox
	local btn = UIKit.button(merged({
		Name = "Key",
		Text = "",
		FontFace = F.BodyBold,
		TextSize = TS.Label,
		TextColor3 = C.Ground,
		BackgroundColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(KIT.KeyMinWidth, KIT.KeyHeight),
		Parent = parent,
	}, props))
	local pad = UIKit.padding(btn, 0, padding or KIT.KeyPadding, 0, padding or KIT.KeyPadding)
	UIKit.setFocusRing(btn)
	local binding = UIKit.bindStates(btn, function() end)
	local key = keyText
	local waiting = false
	local refusal = 0
	-- Cette méthode permet de réafficher la touche ou l'attente lorsqu'un état change ou qu'un refus expire.
	local function show()
		local side = padding or if waiting then KIT.KeyWaitPadding else KIT.KeyPadding
		pad.PaddingLeft, pad.PaddingRight = UDim.new(0, side), UDim.new(0, side)
		btn.BackgroundColor3 = if waiting then C.Accent else C.Bone
		if waiting then
			Locale.apply(btn, "Appuie…")
		else
			-- Nom de touche : déjà lisible dans les deux langues (LocalSettings.keyText), jamais traduit
			Locale.bind(btn, function()
				return key
			end)
		end
	end
	show()
	return {
		Instance = btn,
		setEnabled = binding.setEnabled,
		onActivated = activator(btn, binding),
		setKey = function(text: string)
			key = text
			show()
		end,
		setWaiting = function(value: boolean)
			waiting = value
			show()
		end,
		refuse = function(reason: string)
			refusal += 1
			local ticket = refusal
			-- La saisie reste ouverte : le motif passe, puis « Appuie… » revient (ou la touche, si l'attente a cessé)
			btn.BackgroundColor3 = C.Bone
			Locale.apply(btn, reason)
			task.delay(UIKitRules.KEY_REFUSAL_TIME, function()
				if refusal == ticket and btn.Parent then
					show()
				end
			end)
		end,
	}
end

export type ProgressBar = {
	Instance: Frame,
	setFraction: (fraction: number) -> (),
}

-- Cette méthode permet de créer une barre de progression (piste os à 0,78, 0,70 en partie ; partie remplie os) lorsqu'une
-- mission ou un objectif montre son avancement ; pleine largeur du parent, 4 px de haut par défaut.
function UIKit.progressBar(parent: Instance, fraction: number, inGame: boolean?, props: { [string]: any }?): ProgressBar
	local track = UIKit.frame(merged({
		Name = "Progress",
		Size = UDim2.new(1, 0, 0, KIT.SliderTrack),
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = if inGame then SURF.TrackInGame else SURF.Track,
		Parent = parent,
	}, props))
	local fill = UIKit.frame({ Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.Bone, Parent = track })
	-- Cette méthode permet de poser la part remplie (bornée à [0, 1]) lorsque l'avancement change.
	local function setFraction(value: number)
		fill.Size = UDim2.fromScale(math.clamp(value, 0, 1), 1)
	end
	setFraction(fraction)
	return { Instance = track, setFraction = setFraction }
end

export type MenuBlock = {
	Instance: ScrollingFrame,
	block: Frame,
	onLayout: (callback: (layout: UIKitRules.MenuLayout) -> ()) -> (),
}

-- Cette méthode permet de poser le bloc de 1280 x 720 d'une page de menu refaite (cotes de maquette dedans) lorsqu'elle
-- s'initialise : échelle min(h / 720, w / 1280) bornée, bloc centré, sous les boutons Roblox ; la page défile
-- verticalement quand le bloc dépasse la fenêtre (UIKitRules.menuLayout). `onLayout` suit chaque nouveau placement.
function UIKit.menuBlock(parent: Instance): MenuBlock
	local layoutRef = UITheme.Layout
	local holder = UIKit.create("ScrollingFrame", {
		Name = "MenuBlock",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = C.Bone,
		CanvasSize = UDim2.fromOffset(0, 0),
		ScrollingEnabled = false,
		Parent = parent,
	})
	local block = UIKit.frame({
		Name = "Block",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(layoutRef.ReferenceWidth, layoutRef.ReferenceHeight),
		Parent = holder,
	})
	local scale = UIKit.create("UIScale", { Parent = block })
	local listeners: { (UIKitRules.MenuLayout) -> () } = {}
	local last: UIKitRules.MenuLayout? = nil
	-- Cette méthode permet de replacer le bloc lorsque la fenêtre ou la barre de Roblox change.
	local function update()
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local viewport = camera.ViewportSize
		local layout = UIKitRules.menuLayout(viewport.X, viewport.Y, GuiService.TopbarInset.Max.Y)
		scale.Scale = layout.scale
		block.Position = UDim2.fromOffset(layout.x, layout.y)
		block:SetAttribute("Scale", layout.scale)
		holder.CanvasSize = UDim2.fromOffset(0, layout.canvasHeight)
		holder.ScrollingEnabled = layout.scrolls
		if not layout.scrolls then
			holder.CanvasPosition = Vector2.zero
		end
		last = layout
		for _, listener in listeners do
			listener(layout)
		end
	end
	update()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
	end
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(update)
	return {
		Instance = holder,
		block = block,
		onLayout = function(callback: (UIKitRules.MenuLayout) -> ())
			table.insert(listeners, callback)
			if last then
				callback(last)
			end
		end,
	}
end

return UIKit
