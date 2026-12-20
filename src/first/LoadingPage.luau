-- Page de chargement en charte Podium (#792, maquette V-Chargement, cotes 1080p) : fond d'encre, grand bloc bleu incliné
-- sur toute la hauteur (pied à x 840, rayures, filet jaune), colonne à x 60 / y 225 : pastille jaune (CHARGEMENT,
-- DÉPLOIEMENT…), nom de la map en Oswald 180, ligne d'infos, barre de 10 segments qui va et vient, carte ASTUCE ;
-- vignette de la map à droite, cadre d'encre et ombre jaune. Construite par LoadingScreen (lancement, téléportation) et
-- par les volets de Transition (entrée en partie) : un seul dessin. Dans ReplicatedFirst : ne dépend que de
-- LoadingRules (ReplicatedStorage n'est pas encore là au lancement), sans UIKit.
local TweenService = game:GetService("TweenService")

local LoadingRules = require(script.Parent:WaitForChild("LoadingRules"))

local R = LoadingRules

local LoadingPage = {}

-- Cotes de la maquette (px à 1080p)
local SLAB_LEFT = 840
local STRIPE_LEFT = 816
local STRIPE_WIDTH = 15
local SLAB_RECT = Vector2.new(3600, 6000) -- rectangle tourné, assez grand pour couvrir le bloc en 21:9
local STRIPE_PITCH = 24
local STRIPE_LINE = 3
local STRIPE_TRANSPARENCY = 0.9 -- noir à 10 %
local COLUMN_LEFT = 60
local COLUMN_TOP = 225
local COLUMN_WIDTH = 705
local PILL_HEIGHT = 39
local PILL_PAD = 18
local PILL_CSS = 21
local TITLE_TOP = 282
local TITLE_HEIGHT = 162
local TITLE_CSS = 180
local INFO_TOP = 462
local INFO_HEIGHT = 27
local INFO_CSS = 22
local BAR_TOP = 566
local BAR_HEIGHT = 18
local BAR_GAP = 8
local BAR_ANGLE = 20
local BAR_DIM = 0.82 -- blanc à 18 %
local CARD_TOP = 718
local CARD_BORDER = 6
local CARD_PAD_X = 27
local CARD_PAD_Y = 24
local CARD_TITLE_CSS = 20
local CARD_TITLE_HEIGHT = 29
local CARD_GAP = 9
local CARD_TEXT_CSS = 24
local CARD_LINE = 34 -- interligne 1,4
local PREVIEW_RIGHT = 171 -- bord droit du cadre (1749) au bord de l'écran
local PREVIEW_TOP = 321
local PREVIEW_SIZE = Vector2.new(600, 338)
local PREVIEW_FRAME = 9
local PREVIEW_SHADOW = 21

local CSS_ATTR = "LoadingCss"
local KIND_ATTR = "LoadingKind"

export type Page = {
	gui: ScreenGui,
	-- Cette méthode permet de changer la pastille, le titre, les infos, la vignette et le conseil lorsque l'écran
	-- s'affiche (textes déjà traduits ; `map` nil : pas de vignette ; `tip` nil : pas de carte).
	setContent: (content: Content) -> (),
	-- Cette méthode permet de montrer l'écran avec un fondu (`instant` : d'un coup) puis d'appeler `onDone`.
	show: (instant: boolean?, onDone: (() -> ())?) -> (),
	-- Cette méthode permet de retirer l'écran avec un fondu (`instant` : d'un coup) puis d'appeler `onDone`.
	hide: (instant: boolean?, onDone: (() -> ())?) -> (),
	-- Cette méthode permet d'arrêter la barre d'attente lorsque la page est confiée à Roblox (gui de téléportation).
	stopSweep: () -> (),
}

export type Content = {
	pill: string,
	title: string,
	info: string,
	map: string?,
	tipTitle: string,
	tip: string?,
}

-- Cette méthode permet de créer une Instance avec ses propriétés lorsque la page est construite (pas d'UIKit ici).
local function make(className: string, props: { [string]: any }): any
	local inst = Instance.new(className)
	local parent = props.Parent
	for key, value in props do
		if key ~= "Parent" then
			(inst :: any)[key] = value
		end
	end
	inst.Parent = parent
	return inst
end

-- Cette méthode permet de poser la taille d'un texte de la page à l'échelle `scale` lorsque l'écran change de taille ou
-- que le texte est posé (plancher des petits écrans, UIScale au-delà du plafond de TextSize).
local function applyText(label: TextLabel, scale: number)
	local css = label:GetAttribute(CSS_ATTR)
	local kind = label:GetAttribute(KIND_ATTR)
	if type(css) ~= "number" then
		return
	end
	local size, grow = R.textSize(css, if kind == "display" then "display" else "body", scale)
	label.TextSize = size
	local growScale = label:FindFirstChild("Grow") :: UIScale?
	if growScale then
		growScale.Scale = grow
	end
end

-- Cette méthode permet de poser un texte de la page lorsqu'elle est construite : `css` = taille de la maquette,
-- `kind` « display » (Oswald) ou « body » (Roboto Condensed), `weight` la graisse. Au-delà du plafond de TextSize, une
-- UIScale agrandit le texte (sa taille est alors divisée d'autant).
local function text(props: { [string]: any }, css: number, kind: "display" | "body", weight: Enum.FontWeight): TextLabel
	local _, grow = R.textSize(css, kind, 1)
	local size: UDim2 = props.Size
	props.Size = UDim2.fromOffset(size.X.Offset / grow, size.Y.Offset / grow)
	props.FontFace = Font.new(if kind == "display" then R.FONT_FAMILY else R.BODY_FAMILY, weight)
	props.BackgroundTransparency = 1
	props.TextColor3 = props.TextColor3 or R.TEXT
	props.TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left
	local parent = props.Parent
	props.Parent = nil
	local label = make("TextLabel", props)
	label:SetAttribute(CSS_ATTR, css)
	label:SetAttribute(KIND_ATTR, kind)
	if grow > 1 then
		make("UIScale", { Name = "Grow", Scale = grow, Parent = label })
	end
	applyText(label, 1)
	label.Parent = parent
	return label
end

-- Cette méthode permet de poser un rectangle tourné de `angle` degrés dont le bord gauche passe par le point x du bas
-- de `clip` lorsque le grand bloc ou son filet est construit (le cadre découpe ce qui dépasse), comme UIKit.podiumSlab.
local function slabRect(clip: Frame, name: string, left: number, width: number, color: Color3): Frame
	local rad = math.rad(R.SKEW)
	local half = width / 2
	return make("Frame", {
		Name = name,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, left + half * math.cos(rad), 1, half * math.sin(rad)),
		Size = UDim2.fromOffset(width, SLAB_RECT.Y),
		Rotation = R.SKEW,
		Parent = clip,
	})
end

-- Cette méthode permet de poser un élément incliné (pastille, segment) lorsque la page est construite : un rectangle
-- tourné de `angle` degrés dans un cadre qui le découpe en haut et en bas, comme UIKit.slant. Renvoie le cadre et le
-- remplissage.
local function slant(parent: GuiObject, props: { [string]: any }, angle: number, color: Color3): (Frame, Frame)
	local size: UDim2 = props.Size
	local height = size.Y.Offset
	local shift = height * math.tan(math.rad(angle))
	props.BackgroundTransparency = 1
	props.Parent = parent
	local holder = make("Frame", props)
	local clip = make("Frame", {
		Name = "Clip",
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Position = UDim2.fromOffset(-shift / 2, 0),
		Size = UDim2.new(1, shift, 1, 0),
		Parent = holder,
	})
	local cosAngle = math.cos(math.rad(angle))
	local fill = make("Frame", {
		Name = "Fill",
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Rotation = angle,
		Size = UDim2.new(cosAngle, -shift * cosAngle, 0, (height + 2000 * math.sin(math.rad(angle))) / cosAngle),
		Parent = clip,
	})
	return holder, fill
end

-- Cette méthode permet de construire la page (masquée, sans parent) lorsque l'écran de chargement ou les volets
-- s'initialisent ; `displayOrder` place son ScreenGui.
function LoadingPage.build(name: string, displayOrder: number): Page
	local gui = make("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = displayOrder,
	})
	local root = make("Frame", {
		Name = "Root",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Parent = gui,
	})
	local uiScale = make("UIScale", { Parent = root })
	make("Frame", {
		Name = "Ink",
		BackgroundColor3 = R.INK,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Parent = root,
	})

	-- Grand bloc sur toute la hauteur, rayures parallèles à son bord, filet jaune à sa gauche
	local slabClip = make("Frame", {
		Name = "Slab",
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Size = UDim2.fromScale(1, 1),
		Parent = root,
	})
	local cosSkew = math.cos(math.rad(R.SKEW))
	local slab = slabRect(slabClip, "Fill", SLAB_LEFT, SLAB_RECT.X, R.SLAB)
	for i = 0, math.ceil(SLAB_RECT.X / (STRIPE_PITCH * cosSkew)) do
		make("Frame", {
			Name = "Stripe",
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = STRIPE_TRANSPARENCY,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(i * STRIPE_PITCH * cosSkew, 0),
			Size = UDim2.new(0, STRIPE_LINE * cosSkew, 1, 0),
			Parent = slab,
		})
	end
	slabRect(slabClip, "SignalStripe", STRIPE_LEFT, STRIPE_WIDTH * cosSkew, R.SIGNAL)

	-- Colonne : pastille, titre, infos, barre, carte du conseil
	local column = make("Frame", {
		Name = "Column",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(COLUMN_LEFT, 0),
		Size = UDim2.new(0, COLUMN_WIDTH, 1, 0),
		ZIndex = 2,
		Parent = root,
	})
	local pill = slant(column, {
		Name = "Pill",
		Position = UDim2.fromOffset(0, COLUMN_TOP),
		Size = UDim2.fromOffset(2 * PILL_PAD, PILL_HEIGHT),
		ZIndex = 2,
	}, R.SKEW, R.SIGNAL)
	local pillLabel = text({
		Name = "Label",
		Text = "",
		TextColor3 = R.INK,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, PILL_HEIGHT),
		ZIndex = 3,
		Parent = pill,
	}, PILL_CSS, "display", Enum.FontWeight.Bold)
	-- Pastille calée sur son texte quand il est mesuré (une taille automatique boucle avec un élément incliné)
	pillLabel:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local s = uiScale.Scale
		if s > 0 then
			pill.Size = UDim2.fromOffset(pillLabel.AbsoluteSize.X / s + 2 * PILL_PAD, PILL_HEIGHT)
		end
	end)
	local title = text({
		Name = "Title",
		Text = "",
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(0, TITLE_TOP),
		Size = UDim2.fromOffset(COLUMN_WIDTH, TITLE_HEIGHT),
		ZIndex = 3,
		Parent = column,
	}, TITLE_CSS, "display", Enum.FontWeight.Bold)
	local info = text({
		Name = "Info",
		Text = "",
		TextColor3 = R.TEXT2,
		Position = UDim2.fromOffset(0, INFO_TOP),
		Size = UDim2.fromOffset(COLUMN_WIDTH, INFO_HEIGHT),
		ZIndex = 3,
		Parent = column,
	}, INFO_CSS, "body", Enum.FontWeight.Bold)
	local segmentWidth = (COLUMN_WIDTH - (R.SEGMENTS - 1) * BAR_GAP) / R.SEGMENTS
	local segments: { Frame } = {}
	for i = 1, R.SEGMENTS do
		local _, fill = slant(column, {
			Name = "Segment" .. i,
			Position = UDim2.fromOffset((i - 1) * (segmentWidth + BAR_GAP), BAR_TOP),
			Size = UDim2.fromOffset(segmentWidth, BAR_HEIGHT),
			ZIndex = 2,
		}, BAR_ANGLE, R.TEXT)
		fill.BackgroundTransparency = BAR_DIM
		table.insert(segments, fill)
	end
	local card = make("Frame", {
		Name = "TipCard",
		BackgroundColor3 = R.CARD,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, CARD_TOP),
		Size = UDim2.fromOffset(COLUMN_WIDTH, 2 * CARD_PAD_Y + CARD_TITLE_HEIGHT + CARD_GAP + CARD_LINE),
		Visible = false,
		ZIndex = 2,
		Parent = column,
	})
	make("Frame", {
		Name = "Border",
		BackgroundColor3 = R.SIGNAL,
		BorderSizePixel = 0,
		Size = UDim2.new(0, CARD_BORDER, 1, 0),
		ZIndex = 3,
		Parent = card,
	})
	local tipTitle = text({
		Name = "Title",
		Text = "",
		TextColor3 = R.SIGNAL,
		Position = UDim2.fromOffset(CARD_BORDER + CARD_PAD_X, CARD_PAD_Y),
		Size = UDim2.fromOffset(COLUMN_WIDTH - CARD_BORDER - 2 * CARD_PAD_X, CARD_TITLE_HEIGHT),
		ZIndex = 3,
		Parent = card,
	}, CARD_TITLE_CSS, "display", Enum.FontWeight.SemiBold)
	local tipText = text({
		Name = "Text",
		Text = "",
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		LineHeight = 1.1,
		Position = UDim2.fromOffset(CARD_BORDER + CARD_PAD_X, CARD_PAD_Y + CARD_TITLE_HEIGHT + CARD_GAP),
		Size = UDim2.fromOffset(COLUMN_WIDTH - CARD_BORDER - 2 * CARD_PAD_X, 3 * CARD_LINE),
		ZIndex = 3,
		Parent = card,
	}, CARD_TEXT_CSS, "body", Enum.FontWeight.Regular)
	-- Carte à la hauteur du conseil (une ou plusieurs lignes), marges de la maquette gardées en haut et en bas
	tipText:GetPropertyChangedSignal("TextBounds"):Connect(function()
		local s = uiScale.Scale
		if s <= 0 then
			return
		end
		local lines = math.max(tipText.TextBounds.Y / s, CARD_LINE)
		card.Size = UDim2.fromOffset(COLUMN_WIDTH, 2 * CARD_PAD_Y + CARD_TITLE_HEIGHT + CARD_GAP + lines)
	end)

	-- Vignette de la map, ancrée au bord droit : ombre jaune décalée, cadre d'encre, image
	local preview = make("Frame", {
		Name = "Preview",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -PREVIEW_RIGHT, 0, PREVIEW_TOP),
		Size = UDim2.fromOffset(PREVIEW_SIZE.X + 2 * PREVIEW_FRAME, PREVIEW_SIZE.Y + 2 * PREVIEW_FRAME),
		Visible = false,
		ZIndex = 2,
		Parent = root,
	})
	make("Frame", {
		Name = "Shadow",
		BackgroundColor3 = R.SIGNAL,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(PREVIEW_SHADOW, PREVIEW_SHADOW),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = preview,
	})
	make("Frame", {
		Name = "Frame",
		BackgroundColor3 = R.INK,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = preview,
	})
	local image = make("ImageLabel", {
		Name = "Image",
		BackgroundColor3 = R.INK,
		BorderSizePixel = 0,
		ScaleType = Enum.ScaleType.Crop,
		Position = UDim2.fromOffset(PREVIEW_FRAME, PREVIEW_FRAME),
		Size = UDim2.fromOffset(PREVIEW_SIZE.X, PREVIEW_SIZE.Y),
		ZIndex = 4,
		Parent = preview,
	})

	-- Échelle : une seule UIScale, min(largeur / 1920, hauteur / 1080), racine toujours plein écran
	local function updateScale()
		local camera = workspace.CurrentCamera
		local view = if camera then camera.ViewportSize else Vector2.new(R.WIDTH, R.HEIGHT)
		local s = R.scale(view.X, view.Y)
		uiScale.Scale = s
		root.Size = UDim2.fromScale(1 / s, 1 / s)
		for _, inst in root:GetDescendants() do
			if inst:IsA("TextLabel") then
				applyText(inst, s)
			end
		end
	end
	updateScale()
	local scaleConn: RBXScriptConnection? = nil
	local function watchCamera()
		if scaleConn then
			scaleConn:Disconnect()
		end
		local camera = workspace.CurrentCamera
		if camera then
			scaleConn = camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
			updateScale()
		end
	end
	watchCamera()
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)

	-- Transparences de repos de chaque élément (le fondu part de 1 et y revient)
	local rest: { [Instance]: { [string]: number } } = {}
	for _, inst in gui:GetDescendants() do
		if inst:IsA("TextLabel") then
			rest[inst] = { TextTransparency = inst.TextTransparency }
		elseif inst:IsA("ImageLabel") then
			rest[inst] =
				{ ImageTransparency = inst.ImageTransparency, BackgroundTransparency = inst.BackgroundTransparency }
		elseif inst:IsA("Frame") and inst.BackgroundTransparency < 1 then
			rest[inst] = { BackgroundTransparency = inst.BackgroundTransparency }
		end
	end
	local alpha = make("NumberValue", { Name = "Alpha", Value = 1 })
	-- Cette méthode permet d'appliquer l'opacité `a` (0 : invisible, 1 : au repos) à tous les éléments lorsque le fondu
	-- avance.
	local function applyAlpha(a: number)
		for inst, values in rest do
			for prop, value in values do
				(inst :: any)[prop] = 1 - (1 - value) * a
			end
		end
	end
	alpha.Changed:Connect(applyAlpha)

	-- Barre d'attente : SWEEP_LIT segments jaunes qui vont et viennent tant que la page est affichée
	local sweeping = false
	local function startSweep()
		if sweeping then
			return
		end
		sweeping = true
		task.spawn(function()
			local step = 0
			while sweeping do
				local first = R.sweepStart(step)
				for i, fill in segments do
					local lit = i >= first and i < first + R.SWEEP_LIT
					fill.BackgroundColor3 = if lit then R.SIGNAL else R.TEXT
					local value = if lit then 0 else BAR_DIM
					rest[fill] = { BackgroundTransparency = value }
					fill.BackgroundTransparency = 1 - (1 - value) * alpha.Value
				end
				step += 1
				task.wait(R.SWEEP_STEP)
			end
		end)
	end

	local fadeTween: Tween? = nil
	-- Cette méthode permet d'amener l'opacité à `target` en fondu (ou d'un coup) puis d'appeler `onDone`.
	local function fadeTo(target: number, instant: boolean?, onDone: (() -> ())?)
		if fadeTween then
			fadeTween:Cancel()
			fadeTween = nil
		end
		if instant then
			alpha.Value = target
			applyAlpha(target)
			if onDone then
				onDone()
			end
			return
		end
		local tween = TweenService:Create(
			alpha,
			TweenInfo.new(R.SHUTTER_TIME, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut),
			{ Value = target }
		)
		fadeTween = tween
		tween.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed and onDone then
				onDone()
			end
		end)
		tween:Play()
	end

	local page = { gui = gui }
	function page.setContent(content: Content)
		pillLabel.Text = content.pill
		title.Text = content.title
		info.Text = content.info
		local thumbnail = if content.map then R.THUMBNAILS[content.map] else nil
		preview.Visible = thumbnail ~= nil
		image.Image = thumbnail or ""
		card.Visible = content.tip ~= nil
		tipTitle.Text = content.tipTitle
		tipText.Text = content.tip or ""
	end
	function page.stopSweep()
		sweeping = false
	end
	function page.show(instant: boolean?, onDone: (() -> ())?)
		gui.Enabled = true
		startSweep()
		fadeTo(1, instant, onDone)
	end
	function page.hide(instant: boolean?, onDone: (() -> ())?)
		fadeTo(0, instant, function()
			sweeping = false
			gui.Enabled = false
			if onDone then
				onDone()
			end
		end)
	end
	gui.Enabled = false
	applyAlpha(0)
	alpha.Value = 0
	return page :: any
end

return LoadingPage
